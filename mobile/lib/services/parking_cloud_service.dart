import 'dart:convert';
import 'dart:math' as math;

import 'package:baquia_cloud/baquia_cloud.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n/parking_strings.dart';
import '../domain/models/parking_models.dart';

/// Persisted Google Account session obtained via the Baquía Estacionar browser
/// 1-tap OAuth link-code flow (`baquiaparking://auth?code=...`).
class ParkingAuthSession {
  const ParkingAuthSession({
    required this.uid,
    required this.idToken,
    required this.expiresAtMs,
    this.email,
    this.displayName,
    this.alias,
    this.refreshToken,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final String? alias;
  final String idToken;
  final int expiresAtMs;
  final String? refreshToken;

  bool get canRefresh => (refreshToken ?? '').trim().isNotEmpty;

  /// True when the signed-in Google account matches the configured admin email
  /// (mirrors Web `ADMIN_EMAIL` in `src/App.tsx`). Server endpoints always
  /// enforce authorization independently via Firebase ID token / X-Admin-Key.
  bool get isAdmin {
    final mail = (email ?? '').trim().toLowerCase();
    return mail.isNotEmpty && mail == ParkingCloudService.defaultAdminEmail;
  }

  bool isValidAt(int nowMs) {
    if (uid.trim().isEmpty || idToken.trim().isEmpty) return false;
    if (expiresAtMs <= 0) return false;
    // 30-second safety margin before token expiration.
    return nowMs < (expiresAtMs - 30000);
  }

  /// Display name for private UI (account pill, settings).
  String get bestDisplayName {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final nick = alias?.trim();
    if (nick != null && nick.isNotEmpty) return nick;
    final mail = email?.trim();
    if (mail != null && mail.isNotEmpty) return mail;
    return 'Conductor';
  }

  /// Sanitized public author name guaranteed to satisfy `firestore.rules`:
  /// non-blank, <= 40 chars, never contains `@` / newlines / email PII.
  String get safePublicAuthorName {
    for (final candidate in [displayName, alias]) {
      final raw = (candidate ?? '').trim();
      if (raw.isEmpty || raw.contains('@')) continue;
      final cleaned = raw.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
      if (cleaned.isEmpty) continue;
      final firstWord = cleaned.split(RegExp(r'\s+')).first;
      if (firstWord.isNotEmpty && !firstWord.contains('@')) {
        return firstWord.length > 40 ? firstWord.substring(0, 40) : firstWord;
      }
    }
    return 'Conductor';
  }

  ParkingAuthSession copyWith({
    String? uid,
    String? email,
    String? displayName,
    String? alias,
    String? idToken,
    int? expiresAtMs,
    String? refreshToken,
  }) {
    return ParkingAuthSession(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      alias: alias ?? this.alias,
      idToken: idToken ?? this.idToken,
      expiresAtMs: expiresAtMs ?? this.expiresAtMs,
      refreshToken: refreshToken ?? this.refreshToken,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'uid': uid,
        if (email != null && email!.isNotEmpty) 'email': email,
        if (displayName != null && displayName!.isNotEmpty)
          'displayName': displayName,
        if (alias != null && alias!.isNotEmpty) 'alias': alias,
        'idToken': idToken,
        'expiresAtMs': expiresAtMs,
        if (refreshToken != null && refreshToken!.isNotEmpty)
          'refreshToken': refreshToken,
      };

  factory ParkingAuthSession.fromJson(Map<String, dynamic> json) {
    final rawExpires = json['expiresAtMs'];
    final parsedExpires = switch (rawExpires) {
      int v => v,
      num v => v.toInt(),
      String s => int.tryParse(s) ?? 0,
      _ => 0,
    };
    return ParkingAuthSession(
      uid: (json['uid'] as String? ?? '').trim(),
      email: (json['email'] as String?)?.trim(),
      displayName: (json['displayName'] as String?)?.trim(),
      alias: (json['alias'] as String?)?.trim(),
      idToken: (json['idToken'] as String? ?? '').trim(),
      expiresAtMs: parsedExpires,
      refreshToken: (json['refreshToken'] as String?)?.trim(),
    );
  }
}

class ReportVoteSummary {
  const ReportVoteSummary({
    required this.confirm,
    required this.gone,
    required this.uid,
    required this.loadedAtMs,
    this.mine,
    this.loading = false,
  });

  final int confirm;
  final int gone;
  final SignReportVoteKind? mine;
  final String uid;
  final int loadedAtMs;
  final bool loading;

  ReportVoteSummary copyWith({
    int? confirm,
    int? gone,
    SignReportVoteKind? mine,
    bool clearMine = false,
    String? uid,
    int? loadedAtMs,
    bool? loading,
  }) {
    return ReportVoteSummary(
      confirm: confirm ?? this.confirm,
      gone: gone ?? this.gone,
      mine: clearMine ? null : (mine ?? this.mine),
      uid: uid ?? this.uid,
      loadedAtMs: loadedAtMs ?? this.loadedAtMs,
      loading: loading ?? this.loading,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'confirm': confirm,
        'gone': gone,
        if (mine != null) 'mine': mine!.value,
        'uid': uid,
        'loadedAtMs': loadedAtMs,
      };

  factory ReportVoteSummary.fromJson(Map<String, dynamic> json) {
    final rawMine = json['mine']?.toString();
    return ReportVoteSummary(
      confirm: (json['confirm'] as num?)?.toInt() ?? 0,
      gone: (json['gone'] as num?)?.toInt() ?? 0,
      mine: rawMine == 'confirm'
          ? SignReportVoteKind.confirm
          : (rawMine == 'gone' ? SignReportVoteKind.gone : null),
      uid: (json['uid'] ?? '').toString(),
      loadedAtMs: (json['loadedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class ReportsFetchResult {
  const ReportsFetchResult({
    required this.items,
    required this.fromCache,
    required this.fetchedAtMs,
  });

  final List<SignReport> items;
  final bool fromCache;
  final int fetchedAtMs;
}

class ParkingCloudException implements Exception {
  const ParkingCloudException(
    this.code,
    this.message, {
    this.statusCode,
    this.retryAfterSec,
  });

  final String code;
  final String message;
  final int? statusCode;
  final int? retryAfterSec;

  @override
  String toString() => message;
}

enum SessionMergeAction {
  keepLocal,
  uploadLocal,
  adoptRemote,
  clearLocal,
}

class SessionMergeDecision {
  const SessionMergeDecision({
    required this.action,
    this.session,
    this.staleRemoteIds = const [],
  });

  final SessionMergeAction action;
  final ParkingSession? session;
  final List<String> staleRemoteIds;
}

/// Pure deterministic merge between the offline Phase 3 local session and
/// cloud `parkingSessions` documents for [uid], preserving native AlarmManager
/// reminders intact whenever possible.
SessionMergeDecision mergeLocalAndCloudSession({
  required ParkingSession? local,
  required List<ParkingSession> remoteSessions,
  required String uid,
}) {
  final activeRemotes = remoteSessions.where((s) => s.active).toList()
    ..sort((a, b) => b.parkedAtMs.compareTo(a.parkedAtMs));
  final newestRemote = activeRemotes.isNotEmpty ? activeRemotes.first : null;
  final allRemoteIds = remoteSessions
      .map((s) => s.id)
      .where((id) => id.isNotEmpty)
      .toList(growable: false);

  if (local == null) {
    if (newestRemote == null) {
      return const SessionMergeDecision(action: SessionMergeAction.keepLocal);
    }
    return SessionMergeDecision(
      action: SessionMergeAction.adoptRemote,
      session: newestRemote,
    );
  }

  final isLocalOnly = local.ownerId == 'local' ||
      local.id.startsWith('local_') ||
      local.id.startsWith('local-');

  if (isLocalOnly) {
    if (newestRemote == null || local.parkedAtMs >= newestRemote.parkedAtMs) {
      return SessionMergeDecision(
        action: SessionMergeAction.uploadLocal,
        session: local,
        staleRemoteIds: allRemoteIds,
      );
    }
    return SessionMergeDecision(
      action: SessionMergeAction.adoptRemote,
      session: newestRemote,
    );
  }

  // Local session was previously synced for this account.
  if (local.ownerId == uid) {
    if (newestRemote == null) {
      return const SessionMergeDecision(action: SessionMergeAction.clearLocal);
    }
    if (newestRemote.id == local.id) {
      return SessionMergeDecision(
        action: SessionMergeAction.keepLocal,
        session: local,
      );
    }
    if (newestRemote.parkedAtMs > local.parkedAtMs) {
      return SessionMergeDecision(
        action: SessionMergeAction.adoptRemote,
        session: newestRemote,
      );
    }
    return SessionMergeDecision(
      action: SessionMergeAction.keepLocal,
      session: local,
    );
  }

  // Local session belonged to a different account -> never leak Account A's
  // parked location or private note to Account B.
  if (newestRemote != null) {
    return SessionMergeDecision(
      action: SessionMergeAction.adoptRemote,
      session: newestRemote,
    );
  }
  return const SessionMergeDecision(action: SessionMergeAction.clearLocal);
}

/// Validates CABA coordinate bounds matching `firestore.rules` `isCabaCoords()`.
bool isWithinCabaFirestoreBounds(double lat, double lng) {
  return lat.isFinite &&
      lng.isFinite &&
      lat >= -34.72 &&
      lat <= -34.51 &&
      lng >= -58.55 &&
      lng <= -58.32;
}

/// Generates a Firestore document ID strictly matching `^[a-zA-Z0-9-]{1,128}$`.
String generateSafeFirestoreDocId({String prefix = '', math.Random? random}) =>
    BaquiaCommunityRules.generateSafeFirestoreDocId(
      prefix: prefix,
      random: random,
    );

/// Cloud authentication (1-tap browser + `baquiaparking://auth` deep-link) and
/// direct Firestore REST v1 client targeting `booming-nimbus-45v9p` /
/// `gps-parking-db`, strictly honoring `firestore.rules` without requiring
/// `.jks` or `google-services.json`.
class ParkingCloudService {
  ParkingCloudService({
    http.Client? httpClient,
    String? baseUrl,
    SharedPreferences? prefs,
    int Function()? nowMsProvider,
    math.Random? random,
    this.requestTimeout = const Duration(seconds: 15),
  })  : _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        baseUrl = _stripTrailingSlash(
          (baseUrl ??
                  const String.fromEnvironment(
                    'PARKING_API_BASE_URL',
                    defaultValue: defaultBaseUrl,
                  ))
              .trim(),
        ),
        _prefsCache = prefs,
        _nowMs = nowMsProvider ?? (() => DateTime.now().millisecondsSinceEpoch),
        _random = random ?? math.Random.secure() {
    _authClient = BaquiaAuthClient(
      baseUrl: this.baseUrl,
      httpClient: _client,
      nowMsProvider: _nowMs,
      requestTimeout: requestTimeout,
      store: CallbackBaquiaSessionStore(
        onLoad: () async {
          final s = await loadSession();
          return s == null ? null : _toBaquiaSession(s);
        },
        onSave: (s) => saveSession(_fromBaquiaSession(s)),
        onClear: signOut,
      ),
    );
  }

  static BaquiaCloudSession _toBaquiaSession(ParkingAuthSession s) =>
      BaquiaCloudSession(
        uid: s.uid,
        email: s.email,
        displayName: s.displayName,
        alias: s.alias,
        idToken: s.idToken,
        expiresAtMs: s.expiresAtMs,
        refreshToken: s.refreshToken,
      );

  static ParkingAuthSession _fromBaquiaSession(BaquiaCloudSession s) =>
      ParkingAuthSession(
        uid: s.uid,
        email: s.email,
        displayName: s.displayName,
        alias: s.alias,
        idToken: s.idToken,
        expiresAtMs: s.expiresAtMs,
        refreshToken: s.refreshToken,
      );

  static const String defaultBaseUrl =
      'https://gps-parking-lhoazz2k7q-ue.a.run.app';
  static const String defaultAdminEmail = 'tomasvullo@gmail.com';
  static const String firebaseProjectId = 'booming-nimbus-45v9p';
  static const String firestoreDatabaseId = 'gps-parking-db';
  static const String firestoreDocumentPrefix =
      'projects/$firebaseProjectId/databases/$firestoreDatabaseId/documents';
  static const String firestoreRestBase =
      'https://firestore.googleapis.com/v1/$firestoreDocumentPrefix';

  static const String authSessionStorageKey = 'baquia_parking_auth_session_v1';
  static const String reportsCacheKey = 'baquia_sign_reports_v1';
  static const String votesCacheKey = 'baquia_report_votes_v1';
  static const String sessionsCachePrefix = 'baquia_parking_sessions_v1_';
  static const String runtimeAdminKeyStorageKey =
      'baquia_parking_admin_key_v1';

  static const int reportsCacheTtlMs = 60 * 60 * 1000; // 60 min (matches Web)
  static const int votesCacheTtlMs = 15 * 60 * 1000; // 15 min (matches Web)
  static const int sessionsCacheTtlMs = 15 * 60 * 1000; // 15 min (matches Web)
  static const int maxCachedVoteSummaries = 60;
  static const int reportCooldownMs = 60 * 1000;
  static const int thirtyDaysMs = 2592000000;

  final http.Client _client;
  final bool _ownsClient;
  final String baseUrl;
  SharedPreferences? _prefsCache;
  final int Function() _nowMs;
  final math.Random _random;
  final Duration requestTimeout;
  late final BaquiaAuthClient _authClient;
  final Map<String, String> _memoryFallback = <String, String>{};
  bool _prefsLookupFailed = false;

  Future<ReportsFetchResult>? _reportsInFlight;
  final Map<String, Future<ReportVoteSummary>> _votesInFlight =
      <String, Future<ReportVoteSummary>>{};

  static String _stripTrailingSlash(String url) {
    var clean = url.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean.isEmpty ? defaultBaseUrl : clean;
  }

  /// Browser URL for 1-tap Google Sign-In returning to `baquiaparking://auth?code=...&state=...`.
  String buildLoginUrl({
    String? state,
    AppLang? lang,
  }) {
    final cleanState = state?.trim() ?? '';
    final query = <String, String>{
      'mobileLogin': '1',
      if (lang != null) 'lang': lang.code,
      if (cleanState.isNotEmpty) 'state': cleanState,
    };
    return Uri.parse('$baseUrl/').replace(queryParameters: query).toString();
  }

  /// Public Privacy Policy URL hosted by `server.js` (`/privacy`).
  String buildPrivacyPolicyUrl() => '$baseUrl/privacy';

  /// Clears locally cached community sign reports and vote summaries without
  /// touching user search history or saved auth session.
  Future<void> clearCommunityCaches() async {
    await _removeKey(reportsCacheKey);
    await _removeKey(votesCacheKey);
  }

  /// Public Terms & Legal Disclaimer URL hosted by `server.js` (`/terms`).
  String buildTermsUrl() => '$baseUrl/terms';

  Future<SharedPreferences?> _getPrefs() async {
    if (_prefsCache != null) return _prefsCache;
    if (_prefsLookupFailed) return null;
    try {
      _prefsCache = await SharedPreferences.getInstance();
      return _prefsCache;
    } catch (_) {
      _prefsLookupFailed = true;
      return null;
    }
  }

  Future<String?> _readString(String key) async {
    final prefs = await _getPrefs();
    if (prefs != null) return prefs.getString(key);
    return _memoryFallback[key];
  }

  Future<void> _writeString(String key, String value) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setString(key, value);
    } else {
      _memoryFallback[key] = value;
    }
  }

  Future<void> _removeKey(String key) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.remove(key);
    } else {
      _memoryFallback.remove(key);
    }
  }

  // ---------------------------------------------------------------------------
  // Auth session management (1-tap deep-link + silent refresh)
  // ---------------------------------------------------------------------------

  Future<ParkingAuthSession?> loadSession() async {
    final raw = await _readString(authSessionStorageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final session = ParkingAuthSession.fromJson(decoded);
      if (session.uid.isEmpty || session.idToken.isEmpty) return null;
      return session;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession(ParkingAuthSession session) async {
    await _writeString(authSessionStorageKey, jsonEncode(session.toJson()));
  }

  Future<void> signOut() async {
    final existing = await loadSession();
    await _removeKey(authSessionStorageKey);
    await _removeKey(votesCacheKey);
    await _removeKey(runtimeAdminKeyStorageKey);
    if (existing != null && existing.uid.isNotEmpty) {
      await _removeKey('$sessionsCachePrefix${existing.uid}');
    }
  }

  /// Optional runtime admin key entered locally by an authenticated admin
  /// (never embedded in code/repo; cleared automatically on sign-out).
  Future<String?> loadRuntimeAdminKey() async {
    final raw = (await _readString(runtimeAdminKeyStorageKey))?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<void> saveRuntimeAdminKey(String? key) async {
    final clean = (key ?? '').trim();
    if (clean.isEmpty) {
      await _removeKey(runtimeAdminKeyStorageKey);
    } else {
      await _writeString(runtimeAdminKeyStorageKey, clean);
    }
  }

  /// Exchanges a 6-character single-use link code received from
  /// `baquiaparking://auth?code=...&state=...` (or pasted manually as fallback) via
  /// `baquia_cloud` ([BaquiaAuthClient]), verifying optional Login CSRF [state].
  Future<ParkingAuthSession> exchangeLinkCode(
    String rawCode, {
    String? expectedState,
    String? receivedState,
    AppLang lang = AppLang.es,
  }) async {
    try {
      final session = await _authClient.exchangeLinkCode(
        rawCode,
        expectedState: expectedState,
        receivedState: receivedState,
      );
      return _fromBaquiaSession(session);
    } on BaquiaCloudException catch (e) {
      if (e.code == 'CSRF_STATE_MISMATCH') {
        throw ParkingCloudException(
          'CSRF_STATE_MISMATCH',
          switch (lang) {
            AppLang.en =>
              'Login link could not be verified (security state mismatch). Start sign-in again from the app.',
            AppLang.pt =>
              'Não foi possível verificar o link de login (estado de segurança inválido). Inicie o login novamente pelo app.',
            AppLang.es =>
              'No se pudo verificar el enlace de inicio de sesión (estado de seguridad inválido). Iniciá sesión de nuevo desde la app.',
          },
        );
      }
      if (e.code == 'NETWORK_ERROR') {
        throw ParkingCloudException(
          'NETWORK_ERROR',
          switch (lang) {
            AppLang.en => 'No connection to validate the sign-in code.',
            AppLang.pt => 'Sem conexão para validar o código de login.',
            AppLang.es => 'Sin conexión para validar el código de inicio de sesión.',
          },
        );
      }
      if (e.statusCode != null) {
        throw ParkingCloudException(
          'INVALID_CODE',
          e.message.isNotEmpty
              ? e.message
              : switch (lang) {
                  AppLang.en => 'Code is invalid or expired. Generate a new one.',
                  AppLang.pt => 'O código é inválido ou expirou. Gere um novo.',
                  AppLang.es => 'El código es inválido o expiró. Generá uno nuevo.',
                },
          statusCode: e.statusCode,
        );
      }
      throw ParkingCloudException(
        'INVALID_CODE',
        switch (lang) {
          AppLang.en => 'Enter a 6-character linking code.',
          AppLang.pt => 'Digite um código de vinculação de 6 caracteres.',
          AppLang.es => 'Ingresá un código de vinculación de 6 caracteres.',
        },
      );
    }
  }

  /// Ensures a valid Firebase ID token, silently refreshing via `/api/auth/refresh`
  /// (with concurrent refresh coalescing) through [BaquiaAuthClient].
  Future<ParkingAuthSession> requireValidSession({
    bool forceRefresh = false,
  }) async {
    try {
      final session = await _authClient.ensureValidSession(
        forceRefresh: forceRefresh,
      );
      return _fromBaquiaSession(session);
    } on BaquiaCloudException catch (e) {
      if (e.code == 'AUTH_REQUIRED') {
        throw const ParkingCloudException(
          'AUTH_REQUIRED',
          'Iniciá sesión con Google para continuar.',
        );
      }
      if (e.code == 'NETWORK_ERROR') {
        throw const ParkingCloudException(
          'NETWORK_ERROR',
          'Sin conexión para renovar tu sesión de Google.',
        );
      }
      if (!e.isAuthFailure) {
        throw ParkingCloudException(
          e.code,
          e.message.isNotEmpty
              ? e.message
              : 'Servicio de autenticación temporalmente no disponible.',
          statusCode: e.statusCode,
        );
      }
      throw ParkingCloudException(
        'AUTH_EXPIRED',
        'Tu sesión venció. Volvé a iniciar sesión con Google.',
        statusCode: e.statusCode,
      );
    }
  }

  Future<http.Response> _authedRequest(
    Future<http.Response> Function(ParkingAuthSession session) send,
  ) async {
    var session = await requireValidSession();
    http.Response resp;
    try {
      resp = await send(session).timeout(requestTimeout);
    } catch (_) {
      throw const ParkingCloudException(
        'NETWORK_ERROR',
        'Sin conexión con la nube. Revisá tu internet.',
      );
    }
    if (resp.statusCode == 401 && session.canRefresh) {
      session = await requireValidSession(forceRefresh: true);
      try {
        resp = await send(session).timeout(requestTimeout);
      } catch (_) {
        throw const ParkingCloudException(
          'NETWORK_ERROR',
          'Sin conexión con la nube. Revisá tu internet.',
        );
      }
    }
    if (resp.statusCode == 401) {
      await signOut();
      throw const ParkingCloudException(
        'AUTH_EXPIRED',
        'Tu sesión de Google expiró. Iniciá sesión nuevamente.',
        statusCode: 401,
      );
    }
    return resp;
  }

  // ---------------------------------------------------------------------------
  // 1. Community Sign Reports (`/signReports` + `/userReportLimits`)
  // ---------------------------------------------------------------------------

  Future<ReportsFetchResult?> readCachedReports() async {
    final raw = await _readString(reportsCacheKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final fetchedAtMs = (decoded['fetchedAtMs'] as num?)?.toInt() ?? 0;
      final rawItems = decoded['items'];
      if (rawItems is! List) return null;
      final items = rawItems
          .whereType<Map<String, dynamic>>()
          .map(SignReport.fromJson)
          .where((r) => r.id.isNotEmpty)
          .toList(growable: false);
      return ReportsFetchResult(
        items: items,
        fromCache: true,
        fetchedAtMs: fetchedAtMs,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveReportsCache(List<SignReport> items, {int? fetchedAtMs}) async {
    final payload = <String, dynamic>{
      'fetchedAtMs': fetchedAtMs ?? _nowMs(),
      'items': items.take(200).map((r) => r.toJson()).toList(growable: false),
    };
    await _writeString(reportsCacheKey, jsonEncode(payload));
  }

  Future<ReportsFetchResult> fetchPublicSignReports({bool force = false}) async {
    final cached = await readCachedReports();
    if (!force &&
        cached != null &&
        _nowMs() - cached.fetchedAtMs < reportsCacheTtlMs) {
      return cached;
    }

    if (!force && _reportsInFlight != null) {
      return _reportsInFlight!;
    }

    late Future<ReportsFetchResult> work;
    work = () async {
      try {
        final resp = await _authedRequest(
          (session) => _client.post(
            Uri.parse('$firestoreRestBase:runQuery'),
            headers: _firestoreHeaders(session.idToken),
            body: jsonEncode(<String, dynamic>{
              'structuredQuery': <String, dynamic>{
                'from': [
                  <String, dynamic>{'collectionId': 'signReports'},
                ],
                'where': <String, dynamic>{
                  'fieldFilter': <String, dynamic>{
                    'field': <String, dynamic>{'fieldPath': 'isPublic'},
                    'op': 'EQUAL',
                    'value': <String, dynamic>{'booleanValue': true},
                  },
                },
                'limit': 200,
              },
            }),
          ),
        );

        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          if (cached != null) return cached;
          throw ParkingCloudException(
            'FIRESTORE_ERROR',
            'No se pudieron cargar los reportes comunitarios (HTTP ${resp.statusCode}).',
            statusCode: resp.statusCode,
          );
        }

        final rows = _decodeQueryDocuments(resp.body);
        final items = rows
            .map(_signReportFromFirestoreDoc)
            .whereType<SignReport>()
            .toList()
          ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));

        final now = _nowMs();
        await saveReportsCache(items, fetchedAtMs: now);
        return ReportsFetchResult(
          items: items,
          fromCache: false,
          fetchedAtMs: now,
        );
      } on ParkingCloudException {
        rethrow;
      } catch (_) {
        if (cached != null) return cached;
        throw const ParkingCloudException(
          'NETWORK_ERROR',
          'No se pudieron cargar los reportes comunitarios.',
        );
      } finally {
        if (identical(_reportsInFlight, work)) {
          _reportsInFlight = null;
        }
      }
    }();

    _reportsInFlight = work;
    return work;
  }

  /// Atomically creates a document in `signReports/{reportId}` and creates or
  /// updates `userReportLimits/{uid}` in a single Firestore `:commit` request,
  /// respecting the 60-second cooldown and every validator in `firestore.rules`.
  Future<SignReport> createSignReport({
    required double lat,
    required double lng,
    required String street,
    required String altura,
    required String lado,
    required String barrio,
    required SignReportCategory category,
    required SignReportSchedule schedule,
    required String note,
  }) async {
    if (!isWithinCabaFirestoreBounds(lat, lng)) {
      throw const ParkingCloudException(
        'OUTSIDE_CABA',
        'El punto elegido está fuera del área de CABA.',
      );
    }
    final cleanStreet = _truncate(street.trim(), 120);
    if (cleanStreet.isEmpty) {
      throw const ParkingCloudException(
        'VALIDATION_ERROR',
        'Indicá al menos el nombre de la calle.',
      );
    }

    final session = await requireValidSession();

    // 1. Check existing rate limit document `/userReportLimits/{uid}`
    final limitPath = '$firestoreDocumentPrefix/userReportLimits/${session.uid}';
    final limitResp = await _authedRequest(
      (s) => _client.get(
        Uri.parse('$firestoreRestBase/userReportLimits/${Uri.encodeComponent(s.uid)}'),
        headers: _firestoreHeaders(s.idToken),
      ),
    );

    var limitExists = false;
    if (limitResp.statusCode == 200) {
      limitExists = true;
      final limitDoc = _tryDecodeJsonMap(limitResp.body);
      final fields = limitDoc?['fields'];
      if (fields is Map<String, dynamic>) {
        final prevMs = _fsTimestampMs(fields['lastReportAt']);
        if (prevMs > 0) {
          final elapsed = _nowMs() - prevMs;
          if (elapsed >= 0 && elapsed < reportCooldownMs) {
            final waitSec = math.max(1, ((reportCooldownMs - elapsed) / 1000).ceil());
            throw ParkingCloudException(
              'RATE_LIMIT_ACTIVE',
              'Por seguridad podés publicar 1 reporte por minuto. Intentá en ~$waitSec s.',
              retryAfterSec: waitSec,
            );
          }
        }
      }
    } else if (limitResp.statusCode != 404) {
      throw ParkingCloudException(
        'FIRESTORE_ERROR',
        'No se pudo verificar el límite de reportes (HTTP ${limitResp.statusCode}).',
        statusCode: limitResp.statusCode,
      );
    }

    final reportId = generateSafeFirestoreDocId(prefix: 'r-', random: _random);
    final cleanLat = double.parse(lat.toStringAsFixed(6));
    final cleanLng = double.parse(lng.toStringAsFixed(6));
    final cleanAltura = _truncate(altura.trim(), 40);
    final cleanLado = (lado == 'I' || lado == 'D') ? lado : '';
    final cleanBarrio = _truncate(barrio.trim(), 60);
    final cleanNote = _truncate(note.trim(), 280);
    final safeAuthor = session.safePublicAuthorName;

    final reportWrite = <String, dynamic>{
      'update': <String, dynamic>{
        'name': '$firestoreDocumentPrefix/signReports/$reportId',
        'fields': <String, dynamic>{
          'ownerId': _fsString(session.uid),
          'authorName': _fsString(safeAuthor),
          'isPublic': _fsBool(true),
          'lat': _fsDouble(cleanLat),
          'lng': _fsDouble(cleanLng),
          'street': _fsString(cleanStreet),
          'altura': _fsString(cleanAltura),
          'lado': _fsString(cleanLado),
          'barrio': _fsString(cleanBarrio),
          'category': _fsString(category.value),
          'schedule': _fsString(schedule.value),
          'note': _fsString(cleanNote),
        },
      },
      'currentDocument': <String, dynamic>{'exists': false},
      'updateTransforms': [
        <String, dynamic>{
          'fieldPath': 'createdAt',
          'setToServerValue': 'REQUEST_TIME',
        },
      ],
    };

    final Map<String, dynamic> limitWrite;
    if (limitExists) {
      limitWrite = <String, dynamic>{
        'update': <String, dynamic>{
          'name': limitPath,
          'fields': <String, dynamic>{
            'lastReportId': _fsString(reportId),
          },
        },
        'updateMask': <String, dynamic>{
          'fieldPaths': ['lastReportId'],
        },
        'currentDocument': <String, dynamic>{'exists': true},
        'updateTransforms': [
          <String, dynamic>{
            'fieldPath': 'lastReportAt',
            'setToServerValue': 'REQUEST_TIME',
          },
        ],
      };
    } else {
      limitWrite = <String, dynamic>{
        'update': <String, dynamic>{
          'name': limitPath,
          'fields': <String, dynamic>{
            'ownerId': _fsString(session.uid),
            'lastReportId': _fsString(reportId),
          },
        },
        'currentDocument': <String, dynamic>{'exists': false},
        'updateTransforms': [
          <String, dynamic>{
            'fieldPath': 'lastReportAt',
            'setToServerValue': 'REQUEST_TIME',
          },
        ],
      };
    }

    final commitResp = await _authedRequest(
      (s) => _client.post(
        Uri.parse('$firestoreRestBase:commit'),
        headers: _firestoreHeaders(s.idToken),
        body: jsonEncode(<String, dynamic>{
          'writes': [reportWrite, limitWrite],
        }),
      ),
    );

    if (commitResp.statusCode < 200 || commitResp.statusCode >= 300) {
      if (commitResp.statusCode == 403 && limitExists) {
        throw const ParkingCloudException(
          'RATE_LIMIT_ACTIVE',
          'Esperá al menos 60 segundos entre reportes comunitarios.',
          statusCode: 403,
          retryAfterSec: 60,
        );
      }
      throw ParkingCloudException(
        'FIRESTORE_ERROR',
        'No se pudo publicar el reporte (HTTP ${commitResp.statusCode}).',
        statusCode: commitResp.statusCode,
      );
    }

    final created = SignReport(
      id: reportId,
      ownerId: session.uid,
      authorName: safeAuthor,
      isPublic: true,
      lat: cleanLat,
      lng: cleanLng,
      street: cleanStreet,
      altura: cleanAltura,
      lado: cleanLado,
      barrio: cleanBarrio,
      category: category,
      schedule: schedule,
      note: cleanNote,
      createdAtMs: _nowMs(),
    );

    final cached = await readCachedReports();
    final updatedList = <SignReport>[
      created,
      ...?cached?.items.where((r) => r.id != created.id),
    ];
    await saveReportsCache(
      updatedList,
      fetchedAtMs: cached?.fetchedAtMs ?? _nowMs(),
    );
    return created;
  }

  Future<void> deleteSignReport(String reportId) async {
    final cleanId = reportId.trim();
    if (cleanId.isEmpty) return;

    final resp = await _authedRequest(
      (s) => _client.delete(
        Uri.parse('$firestoreRestBase/signReports/${Uri.encodeComponent(cleanId)}'),
        headers: _firestoreHeaders(s.idToken),
      ),
    );
    if (resp.statusCode != 200 &&
        resp.statusCode != 204 &&
        resp.statusCode != 404) {
      throw ParkingCloudException(
        'FIRESTORE_ERROR',
        'No se pudo borrar el reporte (HTTP ${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }

    final cached = await readCachedReports();
    if (cached != null) {
      await saveReportsCache(
        cached.items.where((r) => r.id != cleanId).toList(growable: false),
        fetchedAtMs: cached.fetchedAtMs,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 2. Community Votes (`/signReportVotes`, unique vote + anti-self-vote)
  // ---------------------------------------------------------------------------

  Future<Map<String, ReportVoteSummary>> _readVotesCacheMap() async {
    final raw = await _readString(votesCacheKey);
    if (raw == null || raw.isEmpty) return <String, ReportVoteSummary>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return <String, ReportVoteSummary>{};
      final out = <String, ReportVoteSummary>{};
      for (final entry in decoded.entries) {
        if (entry.value is Map<String, dynamic>) {
          out[entry.key] =
              ReportVoteSummary.fromJson(entry.value as Map<String, dynamic>);
        }
      }
      return out;
    } catch (_) {
      return <String, ReportVoteSummary>{};
    }
  }

  Future<ReportVoteSummary?> getCachedVoteSummary(
    String reportId,
    String uid,
  ) async {
    final map = await _readVotesCacheMap();
    final entry = map[reportId];
    if (entry == null || entry.uid != uid) return null;
    if (_nowMs() - entry.loadedAtMs >= votesCacheTtlMs) return null;
    return entry;
  }

  Future<void> saveCachedVoteSummary(
    String reportId,
    ReportVoteSummary summary,
  ) async {
    final map = await _readVotesCacheMap();
    map[reportId] = summary;
    if (map.length > maxCachedVoteSummaries) {
      final keys = map.keys.toList()
        ..sort((a, b) => map[a]!.loadedAtMs.compareTo(map[b]!.loadedAtMs));
      for (final k in keys.take(map.length - maxCachedVoteSummaries)) {
        map.remove(k);
      }
    }
    final serialized = <String, dynamic>{
      for (final e in map.entries) e.key: e.value.toJson(),
    };
    await _writeString(votesCacheKey, jsonEncode(serialized));
  }

  Future<ReportVoteSummary> fetchVotesForReport(
    String reportId, {
    bool force = false,
  }) async {
    final session = await requireValidSession();
    if (!force) {
      final cached = await getCachedVoteSummary(reportId, session.uid);
      if (cached != null) return cached;
      final existing = _votesInFlight[reportId];
      if (existing != null) return existing;
    }

    late Future<ReportVoteSummary> work;
    work = () async {
      try {
        final resp = await _authedRequest(
          (s) => _client.post(
            Uri.parse('$firestoreRestBase:runQuery'),
            headers: _firestoreHeaders(s.idToken),
            body: jsonEncode(<String, dynamic>{
              'structuredQuery': <String, dynamic>{
                'from': [
                  <String, dynamic>{'collectionId': 'signReportVotes'},
                ],
                'where': <String, dynamic>{
                  'compositeFilter': <String, dynamic>{
                    'op': 'AND',
                    'filters': [
                      <String, dynamic>{
                        'fieldFilter': <String, dynamic>{
                          'field': <String, dynamic>{'fieldPath': 'isPublic'},
                          'op': 'EQUAL',
                          'value': <String, dynamic>{'booleanValue': true},
                        },
                      },
                      <String, dynamic>{
                        'fieldFilter': <String, dynamic>{
                          'field': <String, dynamic>{'fieldPath': 'reportId'},
                          'op': 'EQUAL',
                          'value': <String, dynamic>{'stringValue': reportId},
                        },
                      },
                    ],
                  },
                },
                'limit': 200,
              },
            }),
          ),
        );

        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw ParkingCloudException(
            'FIRESTORE_ERROR',
            'No se pudieron cargar los votos (HTTP ${resp.statusCode}).',
            statusCode: resp.statusCode,
          );
        }

        final docs = _decodeQueryDocuments(resp.body);
        var confirm = 0;
        var gone = 0;
        SignReportVoteKind? mine;
        for (final doc in docs) {
          final vote = _signReportVoteFromFirestoreDoc(doc);
          if (vote == null) continue;
          if (vote.vote == SignReportVoteKind.gone) {
            gone += 1;
          } else {
            confirm += 1;
          }
          if (vote.ownerId == session.uid) {
            mine = vote.vote;
          }
        }

        final summary = ReportVoteSummary(
          confirm: confirm,
          gone: gone,
          mine: mine,
          uid: session.uid,
          loadedAtMs: _nowMs(),
        );
        await saveCachedVoteSummary(reportId, summary);
        return summary;
      } finally {
        if (identical(_votesInFlight[reportId], work)) {
          _votesInFlight.remove(reportId);
        }
      }
    }();

    _votesInFlight[reportId] = work;
    return work;
  }

  Future<ReportVoteSummary> voteSignReport({
    required SignReport report,
    required SignReportVoteKind vote,
    ReportVoteSummary? currentSummary,
  }) async {
    final session = await requireValidSession();
    if (report.ownerId == session.uid) {
      throw const ParkingCloudException(
        'SELF_VOTE_FORBIDDEN',
        'No podés votar tu propio reporte.',
      );
    }
    if (currentSummary != null && currentSummary.mine == vote) {
      return currentSummary;
    }

    final voteId = '${report.id}_${session.uid}';
    final voteDocName = '$firestoreDocumentPrefix/signReportVotes/$voteId';

    Future<http.Response> sendUpdate() {
      return _authedRequest(
        (s) => _client.post(
          Uri.parse('$firestoreRestBase:commit'),
          headers: _firestoreHeaders(s.idToken),
          body: jsonEncode(<String, dynamic>{
            'writes': [
              <String, dynamic>{
                'update': <String, dynamic>{
                  'name': voteDocName,
                  'fields': <String, dynamic>{
                    'vote': _fsString(vote.value),
                  },
                },
                'updateMask': <String, dynamic>{
                  'fieldPaths': ['vote'],
                },
                'currentDocument': <String, dynamic>{'exists': true},
                'updateTransforms': [
                  <String, dynamic>{
                    'fieldPath': 'updatedAt',
                    'setToServerValue': 'REQUEST_TIME',
                  },
                ],
              },
            ],
          }),
        ),
      );
    }

    Future<http.Response> sendCreate() {
      return _authedRequest(
        (s) => _client.post(
          Uri.parse('$firestoreRestBase:commit'),
          headers: _firestoreHeaders(s.idToken),
          body: jsonEncode(<String, dynamic>{
            'writes': [
              <String, dynamic>{
                'update': <String, dynamic>{
                  'name': voteDocName,
                  'fields': <String, dynamic>{
                    'ownerId': _fsString(s.uid),
                    'reportId': _fsString(report.id),
                    'isPublic': _fsBool(true),
                    'vote': _fsString(vote.value),
                  },
                },
                'currentDocument': <String, dynamic>{'exists': false},
                'updateTransforms': [
                  <String, dynamic>{
                    'fieldPath': 'createdAt',
                    'setToServerValue': 'REQUEST_TIME',
                  },
                  <String, dynamic>{
                    'fieldPath': 'updatedAt',
                    'setToServerValue': 'REQUEST_TIME',
                  },
                ],
              },
            ],
          }),
        ),
      );
    }

    var persisted = false;
    if (currentSummary?.mine != null) {
      final updateResp = await sendUpdate();
      if (updateResp.statusCode >= 200 && updateResp.statusCode < 300) {
        persisted = true;
      }
    }

    if (!persisted) {
      final checkResp = await _authedRequest(
        (s) => _client.get(
          Uri.parse('$firestoreRestBase/signReportVotes/${Uri.encodeComponent(voteId)}'),
          headers: _firestoreHeaders(s.idToken),
        ),
      );
      final writeResp =
          checkResp.statusCode == 200 ? await sendUpdate() : await sendCreate();
      if (writeResp.statusCode < 200 || writeResp.statusCode >= 300) {
        throw ParkingCloudException(
          'FIRESTORE_ERROR',
          'No se pudo registrar tu voto (HTTP ${writeResp.statusCode}).',
          statusCode: writeResp.statusCode,
        );
      }
    }

    if (currentSummary == null) {
      return fetchVotesForReport(report.id, force: true);
    }

    final prevMine = currentSummary.mine;
    var confirm = currentSummary.confirm;
    var gone = currentSummary.gone;
    if (prevMine == SignReportVoteKind.confirm) {
      confirm = math.max(0, confirm - 1);
    } else if (prevMine == SignReportVoteKind.gone) {
      gone = math.max(0, gone - 1);
    }
    if (vote == SignReportVoteKind.confirm) {
      confirm += 1;
    } else {
      gone += 1;
    }

    final updated = ReportVoteSummary(
      confirm: confirm,
      gone: gone,
      mine: vote,
      uid: session.uid,
      loadedAtMs: _nowMs(),
    );
    await saveCachedVoteSummary(report.id, updated);
    return updated;
  }

  // ---------------------------------------------------------------------------
  // 3. Private Parking Sessions (`/parkingSessions`)
  // ---------------------------------------------------------------------------

  Future<List<ParkingSession>?> _readSessionsCache(String uid) async {
    final raw = await _readString('$sessionsCachePrefix$uid');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final fetchedAtMs = (decoded['fetchedAtMs'] as num?)?.toInt() ?? 0;
      if (_nowMs() - fetchedAtMs >= sessionsCacheTtlMs) return null;
      final rawItems = decoded['items'];
      if (rawItems is! List) return null;
      return rawItems
          .whereType<Map<String, dynamic>>()
          .map(ParkingSession.fromJson)
          .where((s) => s.id.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveSessionsCache(String uid, List<ParkingSession> items) async {
    await _writeString(
      '$sessionsCachePrefix$uid',
      jsonEncode(<String, dynamic>{
        'fetchedAtMs': _nowMs(),
        'items': items.map((s) => s.toJson()).toList(growable: false),
      }),
    );
  }

  Future<List<ParkingSession>> fetchUserSessions({bool force = false}) async {
    final session = await requireValidSession();
    if (!force) {
      final cached = await _readSessionsCache(session.uid);
      if (cached != null) return cached;
    }

    final resp = await _authedRequest(
      (s) => _client.post(
        Uri.parse('$firestoreRestBase:runQuery'),
        headers: _firestoreHeaders(s.idToken),
        body: jsonEncode(<String, dynamic>{
          'structuredQuery': <String, dynamic>{
            'from': [
              <String, dynamic>{'collectionId': 'parkingSessions'},
            ],
            'where': <String, dynamic>{
              'fieldFilter': <String, dynamic>{
                'field': <String, dynamic>{'fieldPath': 'ownerId'},
                'op': 'EQUAL',
                'value': <String, dynamic>{'stringValue': s.uid},
              },
            },
            'limit': 50,
          },
        }),
      ),
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ParkingCloudException(
        'FIRESTORE_ERROR',
        'No se pudieron consultar tus sesiones en la nube (HTTP ${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }

    final items = _decodeQueryDocuments(resp.body)
        .map(_parkingSessionFromFirestoreDoc)
        .whereType<ParkingSession>()
        .toList()
      ..sort((a, b) => b.parkedAtMs.compareTo(a.parkedAtMs));

    await _saveSessionsCache(session.uid, items);
    return items;
  }

  /// Creates a new active `parkingSessions/{id}` document in `gps-parking-db`
  /// and deletes superseded remote session documents in the same commit.
  Future<ParkingSession> saveParkingSessionToCloud(
    ParkingSession input, {
    List<String> existingRemoteIds = const [],
  }) async {
    if (!isWithinCabaFirestoreBounds(input.lat, input.lng)) {
      throw const ParkingCloudException(
        'OUTSIDE_CABA',
        'Solo se pueden sincronizar en la nube ubicaciones dentro de CABA.',
      );
    }
    final authSession = await requireValidSession();

    final now = _nowMs();
    final safeSessionId = generateSafeFirestoreDocId(prefix: 's-', random: _random);
    final cleanLat = double.parse(input.lat.toStringAsFixed(6));
    final cleanLng = double.parse(input.lng.toStringAsFixed(6));
    final cleanStreet = _truncate(input.street.trim(), 120);
    final cleanAltura = _truncate(input.altura.trim(), 40);
    final cleanLado = (input.lado == 'I' || input.lado == 'D') ? input.lado : '';
    final cleanBarrio = _truncate(input.barrio.trim(), 60);
    final cleanRule = input.rule.code.clamp(0, 6);
    final cleanTarifa = input.tarifa.value;
    final cleanBlinkay = _truncate(input.blinkayAddress.trim(), 120);
    final safeParkedAtMs =
        (input.parkedAtMs >= now - thirtyDaysMs + 60000 &&
                input.parkedAtMs <= now + thirtyDaysMs - 60000)
            ? input.parkedAtMs
            : now;
    final cleanStayHours = input.stayHours.round().clamp(1, 72);
    final cleanLeadMin = input.reminderLeadMin.clamp(5, 720);
    final rawNext = input.nextChangeMs;
    final cleanNextChangeMs = (rawNext >= safeParkedAtMs &&
            rawNext <= safeParkedAtMs + thirtyDaysMs)
        ? rawNext
        : 0;
    final cleanNote = _truncate(input.note.trim(), 200);

    final writes = <Map<String, dynamic>>[
      <String, dynamic>{
        'update': <String, dynamic>{
          'name': '$firestoreDocumentPrefix/parkingSessions/$safeSessionId',
          'fields': <String, dynamic>{
            'ownerId': _fsString(authSession.uid),
            'lat': _fsDouble(cleanLat),
            'lng': _fsDouble(cleanLng),
            'street': _fsString(cleanStreet),
            'altura': _fsString(cleanAltura),
            'lado': _fsString(cleanLado),
            'barrio': _fsString(cleanBarrio),
            'rule': _fsInt(cleanRule),
            'tarifa': _fsString(cleanTarifa),
            'blinkayAddress': _fsString(cleanBlinkay),
            'parkedAtMs': _fsInt(safeParkedAtMs),
            'stayHours': _fsInt(cleanStayHours),
            'reminderEnabled': _fsBool(input.reminderEnabled),
            'reminderLeadMin': _fsInt(cleanLeadMin),
            'nextChangeMs': _fsInt(cleanNextChangeMs),
            'note': _fsString(cleanNote),
            'active': _fsBool(true),
          },
        },
        'currentDocument': <String, dynamic>{'exists': false},
        'updateTransforms': [
          <String, dynamic>{
            'fieldPath': 'createdAt',
            'setToServerValue': 'REQUEST_TIME',
          },
          <String, dynamic>{
            'fieldPath': 'updatedAt',
            'setToServerValue': 'REQUEST_TIME',
          },
        ],
      },
    ];

    final resp = await _authedRequest(
      (s) => _client.post(
        Uri.parse('$firestoreRestBase:commit'),
        headers: _firestoreHeaders(s.idToken),
        body: jsonEncode(<String, dynamic>{'writes': writes}),
      ),
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ParkingCloudException(
        'FIRESTORE_ERROR',
        'No se pudo sincronizar la sesión en la nube (HTTP ${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }

    // Best-effort cleanup of superseded remote session docs (matches Web client.ts):
    // if another device already deleted one, ignore 403/404 instead of failing the new save.
    final staleIds = existingRemoteIds
        .where(
          (oldId) =>
              oldId.isNotEmpty &&
              oldId != safeSessionId &&
              !oldId.startsWith('local_') &&
              !oldId.startsWith('local-'),
        )
        .toList(growable: false);
    if (staleIds.isNotEmpty) {
      await Future.wait(
        staleIds.map((oldId) async {
          try {
            await _authedRequest(
              (s) => _client.delete(
                Uri.parse(
                  '$firestoreRestBase/parkingSessions/${Uri.encodeComponent(oldId)}',
                ),
                headers: _firestoreHeaders(s.idToken),
              ),
            );
          } catch (_) {
            // Ignore best-effort cleanup failure
          }
        }),
      );
    }

    final synced = ParkingSession(
      id: safeSessionId,
      ownerId: authSession.uid,
      lat: cleanLat,
      lng: cleanLng,
      street: cleanStreet,
      altura: cleanAltura,
      lado: cleanLado,
      barrio: cleanBarrio,
      rule: RuleCode.fromCode(cleanRule),
      tarifa: TarifaType.fromString(cleanTarifa),
      blinkayAddress: cleanBlinkay,
      parkedAtMs: safeParkedAtMs,
      stayHours: cleanStayHours.toDouble(),
      reminderEnabled: input.reminderEnabled,
      reminderLeadMin: cleanLeadMin,
      nextChangeMs: cleanNextChangeMs,
      note: cleanNote,
      active: true,
      plannedEndMs: input.plannedEndMs,
      alarmMode: input.alarmMode,
      customAlarmAtMs: input.customAlarmAtMs,
    );

    await _saveSessionsCache(authSession.uid, [synced]);
    return synced;
  }

  Future<void> deleteParkingSessionFromCloud(String sessionId) async {
    final cleanId = sessionId.trim();
    if (cleanId.isEmpty ||
        cleanId.startsWith('local_') ||
        cleanId.startsWith('local-')) {
      return;
    }
    final authSession = await requireValidSession();
    final resp = await _authedRequest(
      (s) => _client.delete(
        Uri.parse(
          '$firestoreRestBase/parkingSessions/${Uri.encodeComponent(cleanId)}',
        ),
        headers: _firestoreHeaders(s.idToken),
      ),
    );
    if (resp.statusCode != 200 &&
        resp.statusCode != 204 &&
        resp.statusCode != 404) {
      throw ParkingCloudException(
        'FIRESTORE_ERROR',
        'No se pudo eliminar la sesión en la nube (HTTP ${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }

    final cached = await _readSessionsCache(authSession.uid);
    if (cached != null) {
      await _saveSessionsCache(
        authSession.uid,
        cached.where((s) => s.id != cleanId).toList(growable: false),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 4. Admin-only Back-Office Moderation (`POST /api/admin/validate-mapillary`
  //    & `DELETE /api/admin/reports/:id`) — Mapillary ToS § 5 & § 11 compliant.
  //    Never embeds `ADMIN_API_KEY` or `MAPILLARY_ACCESS_TOKEN`.
  // ---------------------------------------------------------------------------

  Future<MapillaryValidationResult> validateReportWithMapillary({
    required SignReport report,
    int radiusMeters = 45,
    bool bypassCache = false,
    String? adminApiKey,
  }) async {
    final runtimeKey = (adminApiKey ?? await loadRuntimeAdminKey() ?? '').trim();
    final resp = await _authedRequest((session) {
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer ${session.idToken}',
        if (runtimeKey.isNotEmpty) 'X-Admin-Key': runtimeKey,
      };
      return _client.post(
        Uri.parse('$baseUrl/api/admin/validate-mapillary'),
        headers: headers,
        body: jsonEncode(<String, dynamic>{
          'lat': report.lat,
          'lng': report.lng,
          'category': report.category.value,
          'reportedAtMs': report.createdAtMs,
          'radiusMeters': radiusMeters,
          'bypassCache': bypassCache,
        }),
      );
    });

    final decoded = _tryDecodeJsonMap(resp.body);
    if (resp.statusCode == 403) {
      throw ParkingCloudException(
        'FORBIDDEN',
        _extractErrorMessage(decoded) ?? 'Acceso restringido a administradores.',
        statusCode: 403,
      );
    }
    if (resp.statusCode < 200 ||
        resp.statusCode >= 300 ||
        decoded == null ||
        decoded['ok'] != true) {
      throw ParkingCloudException(
        (decoded?['error'] as String?) ?? 'MAPILLARY_ERROR',
        _extractErrorMessage(decoded) ??
            'No se pudo consultar Mapillary (HTTP ${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }

    return MapillaryValidationResult.fromJson(decoded);
  }

  Future<void> adminDeleteSignReport(
    String reportId, {
    String? adminApiKey,
  }) async {
    final cleanId = reportId.trim();
    if (!RegExp(r'^[A-Za-z0-9_-]{4,80}$').hasMatch(cleanId)) {
      throw const ParkingCloudException(
        'INVALID_ID',
        'ID de reporte inválido.',
      );
    }

    final runtimeKey = (adminApiKey ?? await loadRuntimeAdminKey() ?? '').trim();
    final resp = await _authedRequest((session) {
      final headers = <String, String>{
        'Accept': 'application/json',
        'Authorization': 'Bearer ${session.idToken}',
        if (runtimeKey.isNotEmpty) 'X-Admin-Key': runtimeKey,
      };
      return _client.delete(
        Uri.parse('$baseUrl/api/admin/reports/${Uri.encodeComponent(cleanId)}'),
        headers: headers,
      );
    });

    final decoded = _tryDecodeJsonMap(resp.body);
    if (resp.statusCode == 403) {
      throw ParkingCloudException(
        'FORBIDDEN',
        _extractErrorMessage(decoded) ?? 'Acceso restringido a administradores.',
        statusCode: 403,
      );
    }
    if (resp.statusCode < 200 ||
        resp.statusCode >= 300 ||
        (decoded != null && decoded['ok'] == false)) {
      throw ParkingCloudException(
        (decoded?['error'] as String?) ?? 'ADMIN_DELETE_ERROR',
        _extractErrorMessage(decoded) ??
            'No se pudo quitar el reporte (HTTP ${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }

    final cached = await readCachedReports();
    if (cached != null) {
      final updated =
          cached.items.where((r) => r.id != cleanId).toList(growable: false);
      await saveReportsCache(updated, fetchedAtMs: cached.fetchedAtMs);
    }
  }

  /// Saves sanitized user preferences JSON into Firestore `userPreferences/{uid}`
  /// (owner-only, strictly validated by `firestore.rules`).
  Future<void> savePreferencesBackupToCloud(String preferencesJson) async {
    final trimmed = preferencesJson.trim();
    final byteLen = utf8.encode(trimmed).length;
    if (byteLen < 2 || byteLen > 16384) {
      throw const ParkingCloudException(
        'INVALID_PREFS',
        'El tamaño del backup de configuración no es válido.',
      );
    }
    final authSession = await requireValidSession();
    final writes = <Map<String, dynamic>>[
      <String, dynamic>{
        'update': <String, dynamic>{
          'name': '$firestoreDocumentPrefix/userPreferences/${authSession.uid}',
          'fields': <String, dynamic>{
            'ownerId': _fsString(authSession.uid),
            'preferencesJson': _fsString(trimmed),
            'version': _fsInt(1),
          },
        },
        'updateTransforms': [
          <String, dynamic>{
            'fieldPath': 'updatedAt',
            'setToServerValue': 'REQUEST_TIME',
          },
        ],
      },
    ];

    final resp = await _authedRequest(
      (s) => _client.post(
        Uri.parse('$firestoreRestBase:commit'),
        headers: _firestoreHeaders(s.idToken),
        body: jsonEncode(<String, dynamic>{'writes': writes}),
      ),
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ParkingCloudException(
        'FIRESTORE_ERROR',
        'No se pudo guardar el backup en la nube (HTTP ${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }
  }

  /// Loads the user's cloud preferences backup from `userPreferences/{uid}` (or null if none exists).
  Future<CloudPreferencesBackup?> loadPreferencesBackupFromCloud() async {
    final authSession = await requireValidSession();
    final resp = await _authedRequest(
      (s) => _client.get(
        Uri.parse(
          '$firestoreRestBase/userPreferences/${Uri.encodeComponent(authSession.uid)}',
        ),
        headers: _firestoreHeaders(s.idToken),
      ),
    );

    if (resp.statusCode == 404) return null;
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ParkingCloudException(
        'FIRESTORE_ERROR',
        'No se pudo leer el backup en la nube (HTTP ${resp.statusCode}).',
        statusCode: resp.statusCode,
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode(resp.body);
    } catch (_) {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final fields = decoded['fields'];
    if (fields is! Map<String, dynamic>) return null;
    final json = _readFsString(fields['preferencesJson']);
    if (json.isEmpty) return null;
    return CloudPreferencesBackup(
      preferencesJson: json,
      version: _readFsInt(fields['version'], fallback: 1),
      updatedAtMs: _fsTimestampMs(fields['updatedAt']),
    );
  }

  Future<CabaClimaSnapshot?> fetchCabaClimaSnapshot() async {
    if (baseUrl.isEmpty) return null;
    try {
      final resp = await _client
          .get(
            Uri.parse('$baseUrl/api/clima'),
            headers: const <String, String>{'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;
      final decoded = _tryDecodeJsonMap(resp.body);
      if (decoded == null || decoded['ok'] != true) return null;
      return CabaClimaSnapshot(
        rainMm: (decoded['rainMm'] as num?)?.toDouble() ?? 0.0,
        maxRain6h: (decoded['maxRain6h'] as num?)?.toDouble() ?? 0.0,
        windKmh: (decoded['windKmh'] as num?)?.round() ?? 0,
        gustKmh: (decoded['gustKmh'] as num?)?.round() ?? 0,
        stormActive: decoded['stormActive'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<int?> fetchCabaLiveCortesCount() async {
    if (baseUrl.isEmpty) return null;
    try {
      final resp = await _client
          .get(
            Uri.parse('$baseUrl/api/cortes'),
            headers: const <String, String>{'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;
      final decoded = _tryDecodeJsonMap(resp.body);
      if (decoded == null || decoded['live'] != true) return 0;
      final feats = decoded['features'];
      return feats is List ? feats.length : 0;
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

class CabaClimaSnapshot {
  const CabaClimaSnapshot({
    required this.rainMm,
    required this.maxRain6h,
    required this.windKmh,
    required this.gustKmh,
    required this.stormActive,
  });

  final double rainMm;
  final double maxRain6h;
  final int windKmh;
  final int gustKmh;
  final bool stormActive;
}

class CloudPreferencesBackup {
  const CloudPreferencesBackup({
    required this.preferencesJson,
    required this.version,
    required this.updatedAtMs,
  });

  final String preferencesJson;
  final int version;
  final int updatedAtMs;
}

// -----------------------------------------------------------------------------
// Admin-only Mapillary validation DTOs (mirrors server/mapillaryValidator.mjs)
// -----------------------------------------------------------------------------

enum MapillaryValidationVerdict {
  corroborated('corroborated'),
  conflictPostReport('conflict_post_report'),
  manualReviewPostReport('manual_review_post_report'),
  staleImageryDoNotReject('stale_imagery_do_not_reject'),
  noCoverage('no_coverage');

  const MapillaryValidationVerdict(this.value);
  final String value;

  static MapillaryValidationVerdict fromString(String? raw) {
    return MapillaryValidationVerdict.values.firstWhere(
      (v) => v.value == raw,
      orElse: () => MapillaryValidationVerdict.noCoverage,
    );
  }
}

class MapillarySignMatch {
  const MapillarySignMatch({
    required this.id,
    required this.objectValue,
    required this.distanceMeters,
    this.lastSeenDate,
    this.isPostReport = false,
  });

  final String id;
  final String objectValue;
  final int distanceMeters;
  final String? lastSeenDate;
  final bool isPostReport;

  factory MapillarySignMatch.fromJson(Map<String, dynamic> json) {
    return MapillarySignMatch(
      id: (json['id'] ?? '').toString(),
      objectValue: (json['objectValue'] ?? '').toString(),
      distanceMeters: (json['distanceMeters'] as num?)?.round() ?? 0,
      lastSeenDate: (json['lastSeenDate'] as String?)?.trim(),
      isPostReport: json['isPostReport'] == true,
    );
  }
}

class MapillaryImageEvidence {
  const MapillaryImageEvidence({
    required this.id,
    required this.distanceMeters,
    required this.relationToReport,
    required this.thumbUrl,
    required this.viewerUrl,
    this.capturedDate,
    this.isPano = false,
    this.facingTarget = false,
    this.deltaDaysFromReport,
  });

  final String id;
  final String? capturedDate;
  final int distanceMeters;
  final bool isPano;
  final bool facingTarget;
  final String relationToReport; // 'post_report' | 'pre_report' | 'unknown'
  final int? deltaDaysFromReport;
  final String thumbUrl;
  final String viewerUrl;

  factory MapillaryImageEvidence.fromJson(Map<String, dynamic> json) {
    return MapillaryImageEvidence(
      id: (json['id'] ?? '').toString(),
      capturedDate: (json['capturedDate'] as String?)?.trim(),
      distanceMeters: (json['distanceMeters'] as num?)?.round() ?? 0,
      isPano: json['isPano'] == true,
      facingTarget: json['facingTarget'] == true,
      relationToReport: (json['relationToReport'] ?? 'unknown').toString(),
      deltaDaysFromReport: (json['deltaDaysFromReport'] as num?)?.round(),
      thumbUrl: (json['thumbUrl'] ?? '').toString(),
      viewerUrl: (json['viewerUrl'] ?? '').toString(),
    );
  }
}

class MapillaryAttribution {
  const MapillaryAttribution({
    required this.provider,
    required this.license,
    required this.url,
    required this.text,
  });

  static const MapillaryAttribution fallback = MapillaryAttribution(
    provider: 'Mapillary',
    license: 'CC BY-SA 4.0',
    url: 'https://www.mapillary.com',
    text: 'Imágenes y detecciones: Mapillary (CC BY-SA 4.0)',
  );

  final String provider;
  final String license;
  final String url;
  final String text;

  factory MapillaryAttribution.fromJson(Object? raw) {
    if (raw is Map<String, dynamic>) {
      final text = (raw['text'] as String? ?? '').trim();
      final url = (raw['url'] as String? ?? '').trim();
      return MapillaryAttribution(
        provider: (raw['provider'] as String? ?? 'Mapillary').trim(),
        license: (raw['license'] as String? ?? 'CC BY-SA 4.0').trim(),
        url: url.isNotEmpty ? url : fallback.url,
        text: text.isNotEmpty ? text : fallback.text,
      );
    }
    return fallback;
  }
}

class MapillaryValidationResult {
  const MapillaryValidationResult({
    required this.ok,
    required this.verdict,
    required this.confidence,
    required this.canAutoReject,
    required this.headline,
    required this.explanation,
    required this.hasPostReportImage,
    required this.matchingSigns,
    required this.conflictingSigns,
    required this.images,
    required this.attribution,
    this.cached = false,
    this.reportDate,
    this.newestImageDate,
    this.actor,
  });

  final bool ok;
  final bool cached;
  final MapillaryValidationVerdict verdict;
  final String confidence;
  final bool canAutoReject;
  final String headline;
  final String explanation;
  final String? reportDate;
  final String? newestImageDate;
  final bool hasPostReportImage;
  final List<MapillarySignMatch> matchingSigns;
  final List<MapillarySignMatch> conflictingSigns;
  final List<MapillaryImageEvidence> images;
  final MapillaryAttribution attribution;
  final String? actor;

  factory MapillaryValidationResult.fromJson(Map<String, dynamic> json) {
    final rawMatching = json['matchingSigns'];
    final rawConflicting = json['conflictingSigns'];
    final rawImages = json['images'];
    return MapillaryValidationResult(
      ok: json['ok'] == true,
      cached: json['cached'] == true,
      verdict: MapillaryValidationVerdict.fromString(
        json['verdict']?.toString(),
      ),
      confidence: (json['confidence'] ?? 'none').toString(),
      canAutoReject: json['canAutoReject'] == true,
      headline: (json['headline'] ?? '').toString(),
      explanation: (json['explanation'] ?? '').toString(),
      reportDate: (json['reportDate'] as String?)?.trim(),
      newestImageDate: (json['newestImageDate'] as String?)?.trim(),
      hasPostReportImage: json['hasPostReportImage'] == true,
      matchingSigns: rawMatching is List
          ? rawMatching
              .whereType<Map<String, dynamic>>()
              .map(MapillarySignMatch.fromJson)
              .toList(growable: false)
          : const [],
      conflictingSigns: rawConflicting is List
          ? rawConflicting
              .whereType<Map<String, dynamic>>()
              .map(MapillarySignMatch.fromJson)
              .toList(growable: false)
          : const [],
      images: rawImages is List
          ? rawImages
              .whereType<Map<String, dynamic>>()
              .map(MapillaryImageEvidence.fromJson)
              .toList(growable: false)
          : const [],
      attribution: MapillaryAttribution.fromJson(json['attribution']),
      actor: (json['actor'] as String?)?.trim(),
    );
  }
}

// -----------------------------------------------------------------------------
// Firestore REST v1 encoding / decoding helpers
// -----------------------------------------------------------------------------

Map<String, String> _firestoreHeaders(String idToken) => <String, String>{
      'Authorization': 'Bearer $idToken',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

Map<String, dynamic> _fsString(String v) => <String, dynamic>{'stringValue': v};
Map<String, dynamic> _fsBool(bool v) => <String, dynamic>{'booleanValue': v};
Map<String, dynamic> _fsInt(int v) =>
    <String, dynamic>{'integerValue': v.toString()};
Map<String, dynamic> _fsDouble(double v) => <String, dynamic>{'doubleValue': v};

String _truncate(String s, int maxLen) =>
    s.length <= maxLen ? s : s.substring(0, maxLen);

Map<String, dynamic>? _tryDecodeJsonMap(String body) {
  if (body.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

String? _extractErrorMessage(Map<String, dynamic>? decoded) {
  if (decoded == null) return null;
  final err = decoded['error'];
  if (err is String && err.trim().isNotEmpty) return err.trim();
  if (err is Map<String, dynamic>) {
    final m = err['message'];
    if (m is String && m.trim().isNotEmpty) return m.trim();
  }
  final msg = decoded['message'];
  if (msg is String && msg.trim().isNotEmpty) return msg.trim();
  return null;
}

List<Map<String, dynamic>> _decodeQueryDocuments(String body) {
  if (body.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(body);
    if (decoded is! List) return const [];
    final docs = <Map<String, dynamic>>[];
    for (final row in decoded) {
      if (row is Map<String, dynamic> && row['document'] is Map<String, dynamic>) {
        docs.add(row['document'] as Map<String, dynamic>);
      }
    }
    return docs;
  } catch (_) {
    return const [];
  }
}

String _docIdFromName(String? name) {
  if (name == null || name.isEmpty) return '';
  final idx = name.lastIndexOf('/');
  return idx >= 0 ? name.substring(idx + 1) : name;
}

String _readFsString(Object? raw, {String fallback = ''}) {
  if (raw is Map<String, dynamic>) {
    final v = raw['stringValue'];
    if (v is String) return v;
  }
  return fallback;
}

bool _readFsBool(Object? raw, {bool fallback = false}) {
  if (raw is Map<String, dynamic>) {
    final v = raw['booleanValue'];
    if (v is bool) return v;
  }
  return fallback;
}

double _readFsNum(Object? raw, {double fallback = 0}) {
  if (raw is Map<String, dynamic>) {
    final d = raw['doubleValue'];
    if (d is num) return d.toDouble();
    final i = raw['integerValue'];
    if (i is int) return i.toDouble();
    if (i is num) return i.toDouble();
    if (i is String) return double.tryParse(i) ?? fallback;
  }
  return fallback;
}

int _readFsInt(Object? raw, {int fallback = 0}) {
  if (raw is Map<String, dynamic>) {
    final i = raw['integerValue'];
    if (i is int) return i;
    if (i is num) return i.toInt();
    if (i is String) return int.tryParse(i) ?? fallback;
    final d = raw['doubleValue'];
    if (d is num) return d.round();
  }
  return fallback;
}

int _fsTimestampMs(Object? raw) {
  if (raw is Map<String, dynamic>) {
    final ts = raw['timestampValue'];
    if (ts is String && ts.isNotEmpty) {
      final parsed = DateTime.tryParse(ts);
      if (parsed != null) return parsed.millisecondsSinceEpoch;
    }
    return _readFsInt(raw);
  }
  return 0;
}

SignReport? _signReportFromFirestoreDoc(Map<String, dynamic> doc) {
  final id = _docIdFromName(doc['name'] as String?);
  final fields = doc['fields'];
  if (id.isEmpty || fields is! Map<String, dynamic>) return null;
  final rawLado = _readFsString(fields['lado']);
  return SignReport(
    id: id,
    ownerId: _readFsString(fields['ownerId']),
    authorName: _readFsString(fields['authorName'], fallback: 'Conductor'),
    isPublic: _readFsBool(fields['isPublic']),
    lat: _readFsNum(fields['lat']),
    lng: _readFsNum(fields['lng']),
    street: _readFsString(fields['street']),
    altura: _readFsString(fields['altura']),
    lado: (rawLado == 'I' || rawLado == 'D') ? rawLado : '',
    barrio: _readFsString(fields['barrio']),
    category: SignReportCategory.fromString(_readFsString(fields['category'])),
    schedule: SignReportSchedule.fromString(_readFsString(fields['schedule'])),
    note: _readFsString(fields['note']),
    createdAtMs: _fsTimestampMs(fields['createdAt']),
  );
}

SignReportVote? _signReportVoteFromFirestoreDoc(Map<String, dynamic> doc) {
  final id = _docIdFromName(doc['name'] as String?);
  final fields = doc['fields'];
  if (id.isEmpty || fields is! Map<String, dynamic>) return null;
  return SignReportVote(
    id: id,
    ownerId: _readFsString(fields['ownerId']),
    reportId: _readFsString(fields['reportId']),
    vote: SignReportVoteKind.fromString(_readFsString(fields['vote'])),
    createdAtMs: _fsTimestampMs(fields['createdAt']),
  );
}

ParkingSession? _parkingSessionFromFirestoreDoc(Map<String, dynamic> doc) {
  final id = _docIdFromName(doc['name'] as String?);
  final fields = doc['fields'];
  if (id.isEmpty || fields is! Map<String, dynamic>) return null;
  final rawLado = _readFsString(fields['lado']);
  return ParkingSession(
    id: id,
    ownerId: _readFsString(fields['ownerId']),
    lat: _readFsNum(fields['lat']),
    lng: _readFsNum(fields['lng']),
    street: _readFsString(fields['street']),
    altura: _readFsString(fields['altura']),
    lado: (rawLado == 'I' || rawLado == 'D') ? rawLado : '',
    barrio: _readFsString(fields['barrio']),
    rule: RuleCode.tryFromDynamic(_readFsInt(fields['rule'])) ??
        RuleCode.permitted24h,
    tarifa: TarifaType.fromString(_readFsString(fields['tarifa'])),
    blinkayAddress: _readFsString(fields['blinkayAddress']),
    parkedAtMs: _readFsInt(fields['parkedAtMs']),
    stayHours: _readFsNum(fields['stayHours'], fallback: 3),
    reminderEnabled: _readFsBool(fields['reminderEnabled']),
    reminderLeadMin: _readFsInt(fields['reminderLeadMin'], fallback: 30),
    nextChangeMs: _readFsInt(fields['nextChangeMs']),
    note: _readFsString(fields['note']),
    active: _readFsBool(fields['active']),
  );
}
