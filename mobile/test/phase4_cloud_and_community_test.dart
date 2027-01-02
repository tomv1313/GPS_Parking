import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/data/offline_data_loader.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/main.dart';
import 'package:gps_parking/presentation/providers/parking_providers.dart';
import 'package:gps_parking/presentation/widgets/account_cloud_sheet.dart';
import 'package:gps_parking/presentation/widgets/report_sign_sheet.dart';
import 'package:gps_parking/presentation/widgets/selection_summary_card.dart';
import 'package:gps_parking/services/local_pmtiles_provider.dart';
import 'package:gps_parking/services/location_service.dart';
import 'package:gps_parking/services/parking_alarm_service.dart';
import 'package:gps_parking/services/parking_cloud_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePmtilesProvider extends LocalPmtilesProvider {
  _FakePmtilesProvider() : super(registerWithMapLibre: false);

  @override
  Future<String> ensureReady() async => LocalPmtilesProvider.vectorSourceUrl;

  @override
  Future<void> dispose() async {}
}

class _FakeOfflineDataLoader extends OfflineDataLoader {
  @override
  Future<Map<String, String>> loadHolidayMap() async => const {};

  @override
  Future<List<BarrioIndexItem>> loadBarrios() async => const [];
}

class _FakeLocationService extends LocationService {
  _FakeLocationService();

  @override
  Future<bool> hasPermission() async => false;

  @override
  Future<bool> isLocationEnabled() async => false;

  @override
  Stream<GpsFix> watchLocation() => const Stream<GpsFix>.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ParkingCloudService — Auth 1-tap, Refresh & Firestore REST (gps-parking-db)', () {
    test('exchanges 6-char code, persists session, and silently refreshes expired token', () async {
      SharedPreferences.setMockInitialValues({});
      var fakeNow = 1798500000000;
      var refreshCalls = 0;

      final client = MockClient((req) async {
        if (req.url.path == '/api/auth/exchange-code') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['code'], '4K9M2X');
          return http.Response(
            jsonEncode({
              'uid': 'uid-123',
              'email': 'tomas@example.com',
              'displayName': 'Tomás Vullo',
              'alias': 'Tomás',
              'idToken': 'id-token-v1',
              'refreshToken': 'refresh-token-v1',
              'expiresAtMs': fakeNow + 60 * 1000,
            }),
            200,
          );
        }
        if (req.url.path == '/api/auth/refresh') {
          refreshCalls += 1;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['refreshToken'], 'refresh-token-v1');
          return http.Response(
            jsonEncode({
              'uid': 'uid-123',
              'idToken': 'id-token-v2',
              'refreshToken': 'refresh-token-v2',
              'expiresAtMs': fakeNow + 55 * 60 * 1000,
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final cloud = ParkingCloudService(
        httpClient: client,
        baseUrl: 'https://parking.example.com',
        nowMsProvider: () => fakeNow,
      );

      expect(cloud.buildLoginUrl(), 'https://parking.example.com/?mobileLogin=1');

      final session = await cloud.exchangeLinkCode(' 4k9m2x ');
      expect(session.uid, 'uid-123');
      expect(session.safePublicAuthorName, 'Tomás');

      // Advance past expiry -> requireValidSession silently refreshes
      fakeNow += 90 * 1000;
      final refreshed = await cloud.requireValidSession();
      expect(refreshCalls, 1);
      expect(refreshed.idToken, 'id-token-v2');
      expect(refreshed.refreshToken, 'refresh-token-v2');
    });

    test('fetches signReports from gps-parking-db on-demand with 60m local cache', () async {
      SharedPreferences.setMockInitialValues({});
      var fakeNow = 1798500000000;
      var queryCalls = 0;

      final client = MockClient((req) async {
        queryCalls += 1;
        expect(
          req.url.toString(),
          'https://firestore.googleapis.com/v1/projects/booming-nimbus-45v9p/databases/gps-parking-db/documents:runQuery',
        );
        expect(req.headers['Authorization'], 'Bearer tok-1');
        final payload = jsonDecode(req.body) as Map<String, dynamic>;
        final sq = payload['structuredQuery'] as Map<String, dynamic>;
        expect(sq['limit'], 200);
        return http.Response(
          jsonEncode([
            {
              'document': {
                'name':
                    'projects/booming-nimbus-45v9p/databases/gps-parking-db/documents/signReports/rep-1',
                'fields': {
                  'ownerId': {'stringValue': 'uid-other'},
                  'authorName': {'stringValue': 'Ana'},
                  'isPublic': {'booleanValue': true},
                  'lat': {'doubleValue': -34.5917},
                  'lng': {'doubleValue': -58.4027},
                  'street': {'stringValue': 'Agüero'},
                  'altura': {'stringValue': '1650'},
                  'lado': {'stringValue': 'D'},
                  'barrio': {'stringValue': 'Recoleta'},
                  'category': {'stringValue': 'no_parking'},
                  'schedule': {'stringValue': '24h'},
                  'note': {'stringValue': 'Cartel nuevo en poste'},
                  'createdAt': {'timestampValue': '2026-12-30T12:00:00Z'},
                },
              },
            },
          ]),
          200,
        );
      });

      final cloud = ParkingCloudService(
        httpClient: client,
        baseUrl: 'https://parking.example.com',
        nowMsProvider: () => fakeNow,
      );
      await cloud.saveSession(
        ParkingAuthSession(
          uid: 'uid-me',
          idToken: 'tok-1',
          expiresAtMs: fakeNow + 3600000,
          displayName: 'Tomás',
        ),
      );

      final first = await cloud.fetchPublicSignReports();
      expect(first.fromCache, isFalse);
      expect(first.items.length, 1);
      expect(first.items.first.id, 'rep-1');
      expect(first.items.first.street, 'Agüero');
      expect(queryCalls, 1);

      // Within 60m -> served from local cache with 0 Firestore reads
      fakeNow += 15 * 60 * 1000;
      final second = await cloud.fetchPublicSignReports();
      expect(second.fromCache, isTrue);
      expect(second.items.length, 1);
      expect(queryCalls, 1);
    });

    test('createSignReport atomically commits signReports + userReportLimits and enforces 60s rate limit', () async {
      SharedPreferences.setMockInitialValues({});
      const fakeNow = 1798500000000;
      Map<String, dynamic>? capturedCommit;
      var limitExistsOnServer = false;

      final client = MockClient((req) async {
        if (req.method == 'GET' && req.url.path.endsWith('/userReportLimits/uid-me')) {
          if (!limitExistsOnServer) {
            return http.Response('{}', 404);
          }
          return http.Response(
            jsonEncode({
              'fields': {
                'ownerId': {'stringValue': 'uid-me'},
                'lastReportId': {'stringValue': 'r-prev'},
                'lastReportAt': {
                  'timestampValue':
                      DateTime.fromMillisecondsSinceEpoch(fakeNow - 20000, isUtc: true)
                          .toIso8601String(),
                },
              },
            }),
            200,
          );
        }
        if (req.method == 'POST' && req.url.path.endsWith(':commit')) {
          capturedCommit = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response('{"writeResults":[{},{}]}', 200);
        }
        return http.Response('unexpected', 500);
      });

      final cloud = ParkingCloudService(
        httpClient: client,
        baseUrl: 'https://parking.example.com',
        nowMsProvider: () => fakeNow,
      );
      await cloud.saveSession(
        ParkingAuthSession(
          uid: 'uid-me',
          idToken: 'tok-1',
          expiresAtMs: fakeNow + 3600000,
          displayName: 'tomas@example.com', // Must be sanitized to 'Conductor' (no '@')
        ),
      );

      final created = await cloud.createSignReport(
        lat: -34.5917,
        lng: -58.4027,
        street: 'Agüero',
        altura: '1650',
        lado: 'I',
        barrio: 'Recoleta',
        category: SignReportCategory.noParking,
        schedule: SignReportSchedule.always24h,
        note: 'Cartel nuevo',
      );

      expect(RegExp(r'^[a-zA-Z0-9-]{1,128}$').hasMatch(created.id), isTrue);
      expect(created.authorName, 'Conductor');
      expect(created.authorName.contains('@'), isFalse);

      // Verify atomic commit structure matches firestore.rules
      final writes = capturedCommit!['writes'] as List<dynamic>;
      expect(writes.length, 2);
      final reportWrite = writes[0] as Map<String, dynamic>;
      final limitWrite = writes[1] as Map<String, dynamic>;
      expect(
        (reportWrite['update'] as Map)['name'],
        endsWith('/signReports/${created.id}'),
      );
      expect(
        (limitWrite['update'] as Map)['name'],
        endsWith('/userReportLimits/uid-me'),
      );
      expect(
        ((limitWrite['update'] as Map)['fields'] as Map)['lastReportId'],
        {'stringValue': created.id},
      );

      // Rate-limit active (<60s since lastReportAt) -> throws RATE_LIMIT_ACTIVE
      limitExistsOnServer = true;
      await expectLater(
        () => cloud.createSignReport(
          lat: -34.5917,
          lng: -58.4027,
          street: 'Santa Fe',
          altura: '2000',
          lado: '',
          barrio: 'Recoleta',
          category: SignReportCategory.noStopping,
          schedule: SignReportSchedule.weekdays7to21,
          note: '',
        ),
        throwsA(
          isA<ParkingCloudException>().having(
            (e) => e.code,
            'code',
            'RATE_LIMIT_ACTIVE',
          ),
        ),
      );
    });

    test('voteSignReport enforces anti-self-vote and unique {reportId}_{uid} vote switching', () async {
      SharedPreferences.setMockInitialValues({});
      const fakeNow = 1798500000000;
      final commitBodies = <Map<String, dynamic>>[];

      final client = MockClient((req) async {
        if (req.method == 'GET' && req.url.path.contains('/signReportVotes/')) {
          return http.Response('{}', 404);
        }
        if (req.method == 'POST' && req.url.path.endsWith(':commit')) {
          commitBodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response('{"writeResults":[{}]}', 200);
        }
        return http.Response('unexpected', 500);
      });

      final cloud = ParkingCloudService(
        httpClient: client,
        baseUrl: 'https://parking.example.com',
        nowMsProvider: () => fakeNow,
      );
      await cloud.saveSession(
        ParkingAuthSession(
          uid: 'uid-me',
          idToken: 'tok-1',
          expiresAtMs: fakeNow + 3600000,
        ),
      );

      const ownReport = SignReport(
        id: 'rep-own',
        ownerId: 'uid-me',
        authorName: 'Tomás',
        isPublic: true,
        lat: -34.59,
        lng: -58.40,
        street: 'Agüero',
        altura: '1600',
        lado: 'I',
        barrio: 'Recoleta',
        category: SignReportCategory.noParking,
        schedule: SignReportSchedule.always24h,
        note: '',
        createdAtMs: fakeNow,
      );

      // Anti-self-vote blocked
      await expectLater(
        () => cloud.voteSignReport(
          report: ownReport,
          vote: SignReportVoteKind.confirm,
        ),
        throwsA(
          isA<ParkingCloudException>().having(
            (e) => e.code,
            'code',
            'SELF_VOTE_FORBIDDEN',
          ),
        ),
      );

      const otherReport = SignReport(
        id: 'rep-other',
        ownerId: 'uid-other',
        authorName: 'Ana',
        isPublic: true,
        lat: -34.59,
        lng: -58.40,
        street: 'Agüero',
        altura: '1600',
        lado: 'I',
        barrio: 'Recoleta',
        category: SignReportCategory.noParking,
        schedule: SignReportSchedule.always24h,
        note: '',
        createdAtMs: fakeNow,
      );

      // First vote -> create doc rep-other_uid-me
      final s1 = await cloud.voteSignReport(
        report: otherReport,
        vote: SignReportVoteKind.confirm,
        currentSummary: const ReportVoteSummary(
          confirm: 2,
          gone: 0,
          uid: 'uid-me',
          loadedAtMs: fakeNow,
        ),
      );
      expect(s1.confirm, 3);
      expect(s1.gone, 0);
      expect(s1.mine, SignReportVoteKind.confirm);
      final firstWrite = (commitBodies[0]['writes'] as List).first as Map<String, dynamic>;
      expect(
        (firstWrite['update'] as Map)['name'],
        endsWith('/signReportVotes/rep-other_uid-me'),
      );

      // Switch vote to 'gone' -> fast-path update without extra GET
      final s2 = await cloud.voteSignReport(
        report: otherReport,
        vote: SignReportVoteKind.gone,
        currentSummary: s1,
      );
      expect(s2.confirm, 2);
      expect(s2.gone, 1);
      expect(s2.mine, SignReportVoteKind.gone);
      expect(commitBodies.length, 2);
    });

    test('saveParkingSessionToCloud honors firestore.rules field types & deletes old remote IDs', () async {
      SharedPreferences.setMockInitialValues({});
      const fakeNow = 1798500000000;
      Map<String, dynamic>? commitBody;
      final deletedPaths = <String>[];

      final client = MockClient((req) async {
        if (req.method == 'POST' &&
            req.url.path.endsWith('/databases/gps-parking-db/documents:commit')) {
          commitBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response('{"writeResults":[{}]}', 200);
        }
        if (req.method == 'DELETE') {
          deletedPaths.add(req.url.path);
          return http.Response('{}', 200);
        }
        return http.Response('unexpected', 500);
      });

      final cloud = ParkingCloudService(
        httpClient: client,
        baseUrl: 'https://parking.example.com',
        nowMsProvider: () => fakeNow,
      );
      await cloud.saveSession(
        ParkingAuthSession(
          uid: 'uid-me',
          idToken: 'tok-1',
          expiresAtMs: fakeNow + 3600000,
        ),
      );

      const local = ParkingSession(
        id: 'local_1798500000000',
        ownerId: 'local',
        lat: -34.5917,
        lng: -58.4027,
        street: 'AGUERO',
        altura: '1650',
        lado: 'D',
        barrio: 'Recoleta',
        rule: RuleCode.meteredSimple,
        tarifa: TarifaType.simple,
        blinkayAddress: 'Agüero 1650',
        parkedAtMs: fakeNow,
        stayHours: 3,
        reminderEnabled: true,
        reminderLeadMin: 30,
        nextChangeMs: fakeNow + 7200000,
        note: 'Frente a farmacia',
        active: true,
      );

      final synced = await cloud.saveParkingSessionToCloud(
        local,
        existingRemoteIds: const ['s-old-123', 'local_999'],
      );
      expect(synced.ownerId, 'uid-me');
      expect(RegExp(r'^[a-zA-Z0-9-]{4,80}$').hasMatch(synced.id), isTrue);

      final writes = commitBody!['writes'] as List<dynamic>;
      expect(writes.length, 1);
      final fields = ((writes[0] as Map)['update'] as Map)['fields'] as Map<String, dynamic>;
      expect(fields['rule'], {'integerValue': '5'});
      expect(fields['reminderLeadMin'], {'integerValue': '30'});
      expect(fields['active'], {'booleanValue': true});
      // Best-effort delete only remote 's-old-123' (never 'local_999')
      expect(deletedPaths.length, 1);
      expect(deletedPaths.first, endsWith('/parkingSessions/s-old-123'));
    });

    test('mergeLocalAndCloudSession resolves offline-first merges cleanly', () {
      const base = ParkingSession(
        id: 'local_100',
        ownerId: 'local',
        lat: -34.59,
        lng: -58.40,
        street: 'Agüero',
        altura: '1600',
        lado: 'I',
        barrio: 'Recoleta',
        rule: RuleCode.permitted24h,
        tarifa: TarifaType.none,
        blinkayAddress: '',
        parkedAtMs: 2000,
        stayHours: 2,
        reminderEnabled: true,
        reminderLeadMin: 30,
        nextChangeMs: 0,
        note: '',
        active: true,
      );

      // 1. Offline local newer than cloud -> uploadLocal + clean old remote
      final d1 = mergeLocalAndCloudSession(
        local: base,
        remoteSessions: [
          base.copyWith(id: 's-remote-1', ownerId: 'uid-1', parkedAtMs: 1000),
        ],
        uid: 'uid-1',
      );
      expect(d1.action, SessionMergeAction.uploadLocal);
      expect(d1.staleRemoteIds, ['s-remote-1']);

      // 2. Cloud newer than local -> adoptRemote
      final newerRemote = base.copyWith(
        id: 's-remote-2',
        ownerId: 'uid-1',
        parkedAtMs: 5000,
      );
      final d2 = mergeLocalAndCloudSession(
        local: base,
        remoteSessions: [newerRemote],
        uid: 'uid-1',
      );
      expect(d2.action, SessionMergeAction.adoptRemote);
      expect(d2.session?.id, 's-remote-2');

      // 3. Previously synced session deleted on Web -> clearLocal
      final d3 = mergeLocalAndCloudSession(
        local: newerRemote,
        remoteSessions: const [],
        uid: 'uid-1',
      );
      expect(d3.action, SessionMergeAction.clearLocal);

      // 4. Same ID synced -> keepLocal
      final d4 = mergeLocalAndCloudSession(
        local: newerRemote,
        remoteSessions: [newerRemote],
        uid: 'uid-1',
      );
      expect(d4.action, SessionMergeAction.keepLocal);

      // 5. Account switch (Account A local, Account B has no remote) -> clearLocal (no leak)
      final d5 = mergeLocalAndCloudSession(
        local: newerRemote,
        remoteSessions: const [],
        uid: 'uid-2',
      );
      expect(d5.action, SessionMergeAction.clearLocal);
    });
  });

  group('Phase 4 UI — Anonymous-first, Deep-Link Login, Reports & Anti-Self-Vote', () {
    const channel = MethodChannel(ParkingAlarmService.methodChannelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    testWidgets('SelectionSummaryCard shows vote buttons for others and delete (no self-vote) for owner', (tester) async {
      const report = SignReport(
        id: 'rep-42',
        ownerId: 'uid-author',
        authorName: 'Lucía',
        isPublic: true,
        lat: -34.5917,
        lng: -58.4027,
        street: 'Agüero',
        altura: '1650',
        lado: 'I',
        barrio: 'Recoleta',
        category: SignReportCategory.noParking,
        schedule: SignReportSchedule.always24h,
        note: 'Nuevo cartel instalado',
        createdAtMs: 1798500000000,
      );

      SignReportVoteKind? tappedVote;
      var deleted = false;

      // Viewer != author -> vote buttons visible, delete hidden
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelectionSummaryCard(
              feature: const SelectedReport(LngLat(-58.4027, -34.5917), report),
              nowMs: 1798500000000,
              stayHours: 3,
              holidays: const {},
              currentUserUid: 'uid-other',
              reportVoteSummary: const ReportVoteSummary(
                confirm: 4,
                gone: 1,
                uid: 'uid-other',
                loadedAtMs: 1798500000000,
              ),
              onVoteReport: (_, v) => tappedVote = v,
              onDeleteReport: (_) => deleted = true,
              onClose: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('report-vote-confirm-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('report-vote-gone-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('report-delete-btn')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('report-vote-confirm-btn')));
      expect(tappedVote, SignReportVoteKind.confirm);

      // Viewer == author -> own badge + Borrar visible, vote buttons hidden (anti-self-vote)
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelectionSummaryCard(
              feature: const SelectedReport(LngLat(-58.4027, -34.5917), report),
              nowMs: 1798500000000,
              stayHours: 3,
              holidays: const {},
              currentUserUid: 'uid-author',
              reportVoteSummary: const ReportVoteSummary(
                confirm: 4,
                gone: 1,
                uid: 'uid-author',
                loadedAtMs: 1798500000000,
              ),
              onVoteReport: (_, v) => tappedVote = v,
              onDeleteReport: (_) => deleted = true,
              onClose: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('report-own-badge')), findsOneWidget);
      expect(find.byKey(const ValueKey('report-delete-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('report-vote-confirm-btn')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('report-delete-btn')));
      expect(deleted, isTrue);
    });

    testWidgets('ReportSignSheet validates street and submits structured payload', (tester) async {
      ReportSignSubmission? captured;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReportSignSheet(
              draft: const ReportSignDraft(
                lat: -34.5917,
                lng: -58.4027,
                barrio: 'Recoleta',
              ),
              onSubmit: (sub) async {
                captured = sub;
                return null;
              },
            ),
          ),
        ),
      );

      // Empty street triggers inline validation
      await tester.tap(find.byKey(const ValueKey('report-submit-btn')));
      await tester.pump();
      expect(find.text('Indicá al menos el nombre de la calle.'), findsOneWidget);
      expect(captured, isNull);

      await tester.enterText(find.byKey(const ValueKey('report-street-field')), 'Agüero');
      await tester.enterText(find.byKey(const ValueKey('report-altura-field')), '1650');
      await tester.enterText(
        find.byKey(const ValueKey('report-note-field')),
        'Cartel prohibido nuevo',
      );
      await tester.tap(find.byKey(const ValueKey('report-submit-btn')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!.street, 'Agüero');
      expect(captured!.altura, '1650');
      expect(captured!.category, SignReportCategory.noParking);
    });

    testWidgets('ParkingHomeScreen allows full anonymous use and prompts 1-tap login only on Account/Reportar', (tester) async {
      SharedPreferences.setMockInitialValues({
        'baquia_legal_disclaimer_accepted_v1': true,
      });
      String? launchedUrl;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'openExternalUrl') {
          launchedUrl = (call.arguments as Map)['url'] as String?;
          return true;
        }
        return null;
      });

      final cloud = ParkingCloudService(
        baseUrl: 'https://parking.example.com',
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/auth/exchange-code') {
            return http.Response(
              jsonEncode({
                'uid': 'uid-99',
                'email': 'conductor@example.com',
                'displayName': 'Sofía Pérez',
                'idToken': 'tok-99',
                'expiresAtMs': DateTime.now().millisecondsSinceEpoch + 3600000,
              }),
              200,
            );
          }
          if (req.url.path.endsWith(':runQuery')) {
            return http.Response('[]', 200);
          }
          return http.Response('{}', 200);
        }),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
            offlineDataLoaderProvider.overrideWithValue(_FakeOfflineDataLoader()),
            locationServiceProvider.overrideWithValue(_FakeLocationService()),
            parkingCloudServiceProvider.overrideWithValue(cloud),
          ],
          child: BaquiaParkingApp(
            mapBuilder: (
              context, {
              required pmtilesSourceUrl,
              required darkMode,
              required initialView,
              required layers,
              required regimeSnapshot,
              required selectedFeature,
              required userLocation,
              required onSelectFeature,
              required onSelectFeatures,
              required onViewportChanged,
              required onMapReady,
              required onOfflineFallbackChanged,
            }) {
              return const ColoredBox(color: Color(0xFFE2E8F0));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No login wall on startup
      expect(find.byType(AccountCloudSheet), findsNothing);
      expect(find.byKey(const ValueKey('account-cloud-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('report-sign-btn')), findsOneWidget);

      // Tapping Reportar while anonymous opens 1-tap login sheet
      await tester.tap(find.byKey(const ValueKey('report-sign-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(AccountCloudSheet), findsOneWidget);

      // Tapping 1-tap button launches browser to ?mobileLogin=1 with Login CSRF state nonce
      await tester.tap(find.byKey(const ValueKey('google-1tap-login-btn')));
      await tester.pumpAndSettle();
      expect(launchedUrl, isNotNull);
      final parsedLaunch = Uri.parse(launchedUrl!);
      expect('${parsedLaunch.scheme}://${parsedLaunch.host}${parsedLaunch.path}',
          'https://parking.example.com/');
      expect(parsedLaunch.queryParameters['mobileLogin'], '1');
      expect(parsedLaunch.queryParameters['state'], isNotNull);
      expect(parsedLaunch.queryParameters['state']!.length, greaterThanOrEqualTo(16));

      // Submitting fallback 6-char code signs in and activates report pick mode!
      await tester.enterText(
        find.byKey(const ValueKey('manual-auth-code-input')),
        '7X9B2K',
      );
      await tester.tap(find.byKey(const ValueKey('manual-auth-code-submit')));
      await tester.pumpAndSettle();

      expect(find.byType(AccountCloudSheet), findsNothing);
      expect(find.byKey(const ValueKey('report-pick-banner')), findsOneWidget);
    });
  });
}
