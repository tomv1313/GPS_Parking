import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/data/offline_data_loader.dart';
import 'package:gps_parking/data/preferences_repository.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/main.dart';
import 'package:gps_parking/presentation/map/parking_map_style.dart';
import 'package:gps_parking/presentation/providers/parking_providers.dart';
import 'package:gps_parking/presentation/widgets/active_session_banner.dart';
import 'package:gps_parking/presentation/widgets/parking_settings_sheet.dart';
import 'package:gps_parking/presentation/widgets/selection_summary_card.dart';
import 'package:gps_parking/presentation/widgets/street_inspect_bar.dart';
import 'package:gps_parking/services/local_pmtiles_provider.dart';
import 'package:gps_parking/services/location_service.dart';
import 'package:gps_parking/services/official_clock_service.dart';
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

SignReport _sampleReport({
  String id = 'rep-admin-1',
  String ownerId = 'uid-other',
}) {
  return SignReport(
    id: id,
    ownerId: ownerId,
    authorName: 'Lucía',
    isPublic: true,
    lat: -34.5917,
    lng: -58.4027,
    street: 'Agüero',
    altura: '1650',
    lado: 'D',
    barrio: 'Recoleta',
    category: SignReportCategory.noParking,
    schedule: SignReportSchedule.always24h,
    note: 'Cartel nuevo en el poste de la esquina',
    createdAtMs: 1798500000000,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 5 — StreetInspectBar & SelectedPoint', () {
    testWidgets(
      'renders copyable address/coords chips, all 5 street viewers, and Mapillary CC BY-SA 4.0 attribution when requested',
      (tester) async {
        final opened = <(String, String)>[];
        final copied = <(String, String)>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StreetInspectBar(
                lat: -34.591712,
                lng: -58.402734,
                address: 'Agüero 1650 · Recoleta',
                showMapillaryAttribution: true,
                onOpenExternalUrl: (url, label) => opened.add((url, label)),
                onCopied: (label, val) => copied.add((label, val)),
              ),
            ),
          ),
        );

        expect(find.byKey(const ValueKey('street-inspect-bar')), findsOneWidget);
        expect(find.text('Dirección: Agüero 1650 · Recoleta'), findsOneWidget);
        expect(find.text('Ubicación: -34.59171, -58.40273'), findsOneWidget);
        expect(find.text('Mapillary (CC BY-SA 4.0)'), findsOneWidget);

        for (final id in ['streetview', 'mapillary', 'kartaview', 'satellite', 'mapaba']) {
          expect(find.byKey(ValueKey('street-inspect-$id')), findsOneWidget);
        }

        await tester.tap(find.byKey(const ValueKey('street-inspect-copy-address')));
        await tester.tap(find.byKey(const ValueKey('street-inspect-streetview')));
        final mapaba = find.byKey(const ValueKey('street-inspect-mapaba'));
        await tester.ensureVisible(mapaba);
        await tester.pumpAndSettle();
        await tester.tap(mapaba);

        expect(copied.length, 1);
        expect(copied.first.$1, 'Dirección');
        expect(opened.map((e) => e.$2).toList(), ['Street View', 'Mapa BA']);
        expect(opened.first.$1, contains('map_action=pano'));
        expect(opened.last.$1, contains('mapa.buenosaires.gob.ar'));
      },
    );

    test('SelectedPoint is always visible in layers and builds a highlight point GeoJSON', () {
      const point = SelectedPoint(LngLat(-58.4027, -34.5917), label: 'Recoleta');
      expect(
        isSelectedFeatureVisibleInLayers(
          point,
          const LayerVisibility(veredas: false, garages: false, community: false),
        ),
        isTrue,
      );
      final geojson = buildSelectedFeatureCollection(point, enabled: true).toText();
      expect(geojson, contains('"kind":"point_lg"'));
      expect(geojson, contains('-58.4027'));
    });

    testWidgets(
      'ActiveSessionBanner toggles expandable StreetInspectBar for parked car',
      (tester) async {
        final opened = <String>[];
        final session = ParkingSession(
          id: 'sess-1',
          ownerId: 'local',
          lat: -34.5917,
          lng: -58.4027,
          street: 'Agüero',
          altura: '1650',
          lado: 'D',
          barrio: 'Recoleta',
          rule: RuleCode.meteredSimple,
          tarifa: TarifaType.simple,
          blinkayAddress: 'AGUERO 1650',
          parkedAtMs: 1798500000000,
          stayHours: 2,
          reminderEnabled: true,
          reminderLeadMin: 30,
          nextChangeMs: 1798507200000,
          note: 'Frente al kiosco',
          active: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ActiveSessionBanner(
                session: session,
                nowMs: 1798501200000,
                onCenterOnCar: () {},
                onNavigateWalking: () {},
                onFinishSession: () {},
                onOpenExternalUrl: (url, _) => opened.add(url),
              ),
            ),
          ),
        );

        expect(find.byKey(const ValueKey('street-inspect-bar')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('session-inspect-toggle-btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('street-inspect-bar')), findsOneWidget);
        expect(find.text('Ver dónde dejaste el auto:'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('street-inspect-mapillary')));
        expect(opened, hasLength(1));
        expect(opened.first, contains('mapillary.com'));
      },
    );
  });

  group('Phase 5 — Admin Moderation & Mapillary Validation', () {
    test('ParkingAuthSession.isAdmin matches only configured admin email', () {
      const admin = ParkingAuthSession(
        uid: 'u1',
        email: 'TomasVullo@gmail.com',
        idToken: 'tok',
        expiresAtMs: 0,
      );
      const regular = ParkingAuthSession(
        uid: 'u2',
        email: 'conductor@example.com',
        idToken: 'tok',
        expiresAtMs: 0,
      );
      const anonymousEmail = ParkingAuthSession(
        uid: 'u3',
        idToken: 'tok',
        expiresAtMs: 0,
      );

      expect(admin.isAdmin, isTrue);
      expect(regular.isAdmin, isFalse);
      expect(anonymousEmail.isAdmin, isFalse);
    });

    test(
      'ParkingCloudService calls POST /api/admin/validate-mapillary and DELETE /api/admin/reports/:id with Bearer + optional runtime X-Admin-Key',
      () async {
        SharedPreferences.setMockInitialValues({});
        final fakeNow = 1798500000000;
        var validateCalls = 0;
        var deleteCalls = 0;

        final client = MockClient((req) async {
          if (req.method == 'POST' &&
              req.url.path == '/api/admin/validate-mapillary') {
            validateCalls += 1;
            expect(req.headers['Authorization'], 'Bearer admin-tok');
            expect(req.headers['X-Admin-Key'], 'runtime-secret-key');
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['category'], 'no_parking');
            expect(body['radiusMeters'], 45);
            return http.Response(
              jsonEncode({
                'ok': true,
                'cached': false,
                'verdict': 'corroborated',
                'confidence': 'high',
                'canAutoReject': false,
                'headline': 'Cartel corroborado en Mapillary',
                'explanation':
                    'Se detectó regulatory--no-parking a 11 m con captura reciente.',
                'reportDate': '2026-12-30',
                'newestImageDate': '2026-12-28',
                'hasPostReportImage': false,
                'matchingSigns': [
                  {
                    'id': 's1',
                    'objectValue': 'regulatory--no-parking',
                    'distanceMeters': 11,
                    'lastSeenDate': '2026-12-28',
                    'isPostReport': false,
                  },
                ],
                'conflictingSigns': [],
                'images': [
                  {
                    'id': 'img1',
                    'capturedDate': '2026-12-28',
                    'distanceMeters': 14,
                    'isPano': false,
                    'facingTarget': true,
                    'relationToReport': 'pre_report',
                    'deltaDaysFromReport': -2,
                    'thumbUrl': '',
                    'viewerUrl': 'https://www.mapillary.com/app/?pKey=img1',
                  },
                ],
                'attribution': {
                  'provider': 'Mapillary',
                  'license': 'CC BY-SA 4.0',
                  'url': 'https://www.mapillary.com',
                  'text': 'Imágenes y detecciones: Mapillary (CC BY-SA 4.0)',
                },
                'actor': 'tomasvullo@gmail.com',
              }),
              200,
            );
          }

          if (req.method == 'DELETE' &&
              req.url.path == '/api/admin/reports/rep-admin-1') {
            deleteCalls += 1;
            expect(req.headers['Authorization'], 'Bearer admin-tok');
            expect(req.headers['X-Admin-Key'], 'runtime-secret-key');
            return http.Response(
              jsonEncode({'ok': true, 'id': 'rep-admin-1'}),
              200,
            );
          }

          return http.Response(
            jsonEncode({'ok': false, 'message': 'Forbidden'}),
            403,
          );
        });

        final cloud = ParkingCloudService(
          httpClient: client,
          baseUrl: 'https://parking.example.com',
          nowMsProvider: () => fakeNow,
        );
        await cloud.saveSession(
          ParkingAuthSession(
            uid: 'admin-uid',
            email: 'tomasvullo@gmail.com',
            idToken: 'admin-tok',
            expiresAtMs: fakeNow + 3600 * 1000,
          ),
        );
        await cloud.saveRuntimeAdminKey('runtime-secret-key');
        expect(await cloud.loadRuntimeAdminKey(), 'runtime-secret-key');

        final report = _sampleReport();
        await cloud.saveReportsCache([report], fetchedAtMs: fakeNow);

        final validation = await cloud.validateReportWithMapillary(
          report: report,
        );
        expect(validateCalls, 1);
        expect(validation.verdict, MapillaryValidationVerdict.corroborated);
        expect(validation.matchingSigns, hasLength(1));
        expect(validation.attribution.license, 'CC BY-SA 4.0');

        await cloud.adminDeleteSignReport(report.id);
        expect(deleteCalls, 1);

        final afterDelete = await cloud.readCachedReports();
        expect(afterDelete?.items, isEmpty);

        // Runtime key must be wiped on signOut
        await cloud.signOut();
        expect(await cloud.loadRuntimeAdminKey(), isNull);
      },
    );

    testWidgets(
      'SelectionSummaryCard hides MapillaryValidationCard for non-admin and renders full validation + delete flow for admin',
      (tester) async {
        final report = _sampleReport();
        final feat = SelectedReport(LngLat(report.lng, report.lat), report);
        var deleteCalled = false;

        // 1. Non-admin: card MUST NOT appear
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SelectionSummaryCard(
                feature: feat,
                nowMs: 1798500000000,
                stayHours: 2,
                holidays: const {},
                currentUserUid: 'uid-regular',
                isAdminUser: false,
                onOpenExternalUrl: (_, _) {},
                onValidateReportMapillary: (_, {required bypassCache, adminApiKey}) async {
                  throw UnimplementedError();
                },
                onAdminDeleteReport: (_, {adminApiKey}) async {},
                onClose: () {},
              ),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('mapillary-validation-card')), findsNothing);

        // 2. Admin: card renders, validates Mapillary with CC BY-SA 4.0, and deletes after confirm
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SelectionSummaryCard(
                feature: feat,
                nowMs: 1798500000000,
                stayHours: 2,
                holidays: const {},
                currentUserUid: 'uid-admin',
                isAdminUser: true,
                onOpenExternalUrl: (_, _) {},
                onValidateReportMapillary: (_, {required bypassCache, adminApiKey}) async {
                  return const MapillaryValidationResult(
                    ok: true,
                    verdict: MapillaryValidationVerdict.corroborated,
                    confidence: 'high',
                    canAutoReject: false,
                    headline: 'Corroborado',
                    explanation: 'Señal detectada en calle.',
                    reportDate: '2026-12-30',
                    newestImageDate: '2026-12-28',
                    hasPostReportImage: false,
                    matchingSigns: [
                      MapillarySignMatch(
                        id: 'm1',
                        objectValue: 'regulatory--no-parking',
                        distanceMeters: 9,
                        lastSeenDate: '2026-12-28',
                      ),
                    ],
                    conflictingSigns: [],
                    images: [],
                    attribution: MapillaryAttribution.fallback,
                  );
                },
                onAdminDeleteReport: (_, {adminApiKey}) async {
                  deleteCalled = true;
                },
                onClose: () {},
              ),
            ),
          ),
        );

        expect(find.byKey(const ValueKey('mapillary-validation-card')), findsOneWidget);
        expect(find.text('Moderación Mapillary (Admin)'), findsOneWidget);

        final validateBtn = find.byKey(const ValueKey('admin-validate-mapillary-btn'));
        await tester.ensureVisible(validateBtn);
        await tester.pumpAndSettle();
        await tester.tap(validateBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('admin-mapillary-verdict')), findsOneWidget);
        expect(find.text('Corroborado'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('admin-mapillary-attribution')),
          findsOneWidget,
        );
        expect(find.textContaining('CC BY-SA 4.0'), findsWidgets);

        final deleteBtn = find.byKey(const ValueKey('admin-delete-report-btn'));
        await tester.ensureVisible(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('admin-delete-confirm-btn')));
        await tester.pumpAndSettle();

        expect(deleteCalled, isTrue);
      },
    );
  });

  group('Phase 5 — Fullscreen Map Mode, Quick Street Inspect & Play Store Compliance', () {
    testWidgets(
      'ParkingHomeScreen toggles fullscreen mode and opens arbitrary-point StreetInspectBar',
      (tester) async {
        tester.platformDispatcher.localeTestValue = const Locale('es', 'AR');
        addTearDown(tester.platformDispatcher.clearLocaleTestValue);
        SharedPreferences.setMockInitialValues({
          'baquia_legal_disclaimer_accepted_v1': true,
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
              offlineDataLoaderProvider.overrideWithValue(_FakeOfflineDataLoader()),
              locationServiceProvider.overrideWithValue(_FakeLocationService()),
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
                return const SizedBox.expand(child: ColoredBox(color: Colors.grey));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Top overlay visible initially
        expect(find.byKey(const ValueKey('map-top-overlay')), findsOneWidget);
        expect(find.byKey(const ValueKey('fullscreen-toggle-btn')), findsOneWidget);

        // Quick Street Inspect button opens SelectedPoint card with StreetInspectBar
        await tester.tap(find.byKey(const ValueKey('inspect-street-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Inspeccionar punto en calle'), findsOneWidget);
        expect(find.byKey(const ValueKey('street-inspect-bar')), findsOneWidget);

        // Enter fullscreen -> top overlay hides, exit pill appears
        await tester.tap(find.byKey(const ValueKey('fullscreen-toggle-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('map-top-overlay')), findsNothing);
        expect(find.byKey(const ValueKey('exit-fullscreen-btn')), findsOneWidget);

        // Exit fullscreen -> top overlay returns
        await tester.tap(find.byKey(const ValueKey('exit-fullscreen-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('map-top-overlay')), findsOneWidget);
      },
    );

    testWidgets(
      'ParkingSettingsScreen exposes fullscreen toggle and /privacy link',
      (tester) async {
        var fullscreenToggled = false;
        var privacyOpened = false;
        const stubClock = ClockStatus(
          source: ClockSource.device,
          syncedAtMonotonicMs: 0,
          syncedEpochMs: 0,
          skewMs: 0,
          hasSignificantSkew: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ParkingSettingsScreen(
              darkMode: false,
              prefs: const StoredPreferences(language: AppLanguagePreference.es),
              hasGps: false,
              hasSearchAnchor: false,
              clockStatus: stubClock,
              alarmService: ParkingAlarmService(),
              isFullscreen: false,
              onToggleFullscreen: () => fullscreenToggled = true,
              onOpenPrivacyPolicy: () => privacyOpened = true,
              onApplyPatch: (_) {},
              onImportAll: (_) {},
              onResetDefaults: () async {},
              onSyncClock: () async => stubClock,
            ),
          ),
        );

        // Search "pantalla" -> open Appearance sub-page -> scroll to fullscreen tile
        await tester.enterText(
          find.byKey(const ValueKey('settings-search-input')),
          'pantalla',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        final fsTile = find.byKey(const ValueKey('settings-fullscreen-tile'));
        await tester.scrollUntilVisible(
          fsTile,
          300,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        expect(fsTile, findsOneWidget);
        await tester.tap(fsTile);
        await tester.pumpAndSettle();
        expect(fullscreenToggled, isTrue);

        // Fullscreen tile popped back to Hub -> search "privacidad" -> open Contacts & Privacy sub-page
        await tester.enterText(
          find.byKey(const ValueKey('settings-search-input')),
          'privacidad',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        final privacyBtn = find.byKey(const ValueKey('settings-privacy-policy-btn'));
        await tester.scrollUntilVisible(
          privacyBtn,
          300,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.ensureVisible(privacyBtn);
        await tester.pumpAndSettle();
        await tester.tap(privacyBtn);
        expect(privacyOpened, isTrue);
      },
    );

    test(
      'Android manifest, Gradle targetSdk 36+, adaptive icon, splash screen, and /privacy comply with Google Play rules',
      () {
        final cloud = ParkingCloudService(baseUrl: 'https://gps-parking.example.com');
        expect(cloud.buildPrivacyPolicyUrl(), 'https://gps-parking.example.com/privacy');

        final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
        expect(manifest, isNot(contains('REQUEST_IGNORE_BATTERY_OPTIMIZATIONS')));
        expect(manifest, isNot(contains('ACCESS_BACKGROUND_LOCATION')));
        expect(manifest, isNot(contains('SYSTEM_ALERT_WINDOW')));
        expect(manifest, contains('android:roundIcon="@mipmap/ic_launcher_round"'));

        final gradle = File('android/app/build.gradle.kts').readAsStringSync();
        expect(gradle, contains('applicationId = "ar.com.hqsolutions.estacionar"'));
        expect(gradle, contains('compileSdk = 36'));
        expect(gradle, contains('targetSdk = 36'));

        expect(File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml').existsSync(), isTrue);
        expect(File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_round.xml').existsSync(), isTrue);
        expect(File('android/app/src/main/res/drawable/ic_launcher_foreground.xml').existsSync(), isTrue);
        expect(File('android/app/src/main/res/drawable/ic_launcher_background.xml').existsSync(), isTrue);
        expect(File('android/app/src/main/res/drawable/ic_launcher_monochrome.xml').existsSync(), isTrue);
        expect(File('android/app/src/main/res/drawable/splash_logo.xml').existsSync(), isTrue);
        expect(File('android/app/src/main/res/values-v31/styles.xml').existsSync(), isTrue);
        expect(File('android/app/src/main/res/values-night-v31/styles.xml').existsSync(), isTrue);
      },
    );
  });
}
