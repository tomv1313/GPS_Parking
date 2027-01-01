import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/data/offline_data_loader.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/main.dart';
import 'package:gps_parking/presentation/map/parking_map_style.dart';
import 'package:gps_parking/presentation/providers/parking_providers.dart';
import 'package:gps_parking/presentation/widgets/layer_chips_bar.dart';
import 'package:gps_parking/presentation/widgets/parking_map_widget.dart';
import 'package:gps_parking/services/local_pmtiles_provider.dart';
import 'package:gps_parking/services/location_service.dart';
import 'package:gps_parking/services/official_clock_service.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final file = File(key);
    final bytes = await file.readAsBytes();
    return ByteData.sublistView(bytes);
  }
}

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
}

class _FakeLocationService extends LocationService {
  _FakeLocationService(this._result, {super.clockService});

  final LocationResult _result;

  @override
  Future<bool> hasPermission() async => false;

  @override
  Future<LocationResult> getCurrentLocation({
    bool requestPermissionIfNeeded = true,
    bool promptEnableIfDisabled = true,
  }) async {
    return _result;
  }

  @override
  Stream<GpsFix> watchLocation() => const Stream<GpsFix>.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalPmtilesProvider', () {
    test('extracts caba_estacionamiento.pmtiles once and serves exact byte ranges', () async {
      final tmpDir = await Directory.systemTemp.createTemp('baquia_pmtiles_test_');
      final provider = LocalPmtilesProvider(
        bundle: _DiskAssetBundle(),
        supportDirProvider: () async => tmpDir,
        registerWithMapLibre: false,
      );

      try {
        final uri = await provider.ensureReady();
        expect(uri, LocalPmtilesProvider.vectorSourceUrl);
        expect(provider.isReady, isTrue);
        expect(provider.extractedFile?.existsSync(), isTrue);
        expect(provider.fileLength, File(cabaPmtilesAssetPath).lengthSync());

        // PMTiles v3 magic header ("PMTiles") in bytes 0..6
        final headerResp = provider.handleResourceRequest(
          ResourceRequest(
            url: LocalPmtilesProvider.archiveVirtualUrl,
            kind: MapResourceKind.source,
            range: const ResourceRange(start: 0, end: 6),
          ),
        );
        expect(headerResp, isA<ResourceResponseBytes>());
        final headerBytes = (headerResp as ResourceResponseBytes).data;
        expect(utf8.decode(headerBytes), 'PMTiles');

        // Arbitrary tail range clamped safely to archive end
        final tailStart = provider.fileLength - 10;
        final tailResp = provider.handleResourceRequest(
          ResourceRequest(
            url: LocalPmtilesProvider.archiveVirtualUrl,
            kind: MapResourceKind.tile,
            range: ResourceRange(start: tailStart, end: provider.fileLength + 500),
          ),
        );
        expect(tailResp, isA<ResourceResponseBytes>());
        expect((tailResp as ResourceResponseBytes).data.length, 10);

        // Out-of-bounds range returns noContent
        final oobResp = provider.handleResourceRequest(
          ResourceRequest(
            url: LocalPmtilesProvider.archiveVirtualUrl,
            kind: MapResourceKind.tile,
            range: ResourceRange(
              start: provider.fileLength + 10,
              end: provider.fileLength + 20,
            ),
          ),
        );
        expect(oobResp, isA<ResourceResponseNoContent>());

        // Unknown baquia:// path returns notFound
        final notFoundResp = provider.handleResourceRequest(
          ResourceRequest(
            url: 'baquia://unknown.pmtiles',
            kind: MapResourceKind.source,
          ),
        );
        expect(notFoundResp, isA<ResourceResponseNotFound>());
      } finally {
        await provider.dispose();
        await tmpDir.delete(recursive: true);
      }
    });
  });

  group('ParkingMapStyle (13 PMTiles layers, colors, tap resolution)', () {
    final holidays = buildHolidayMap(const [
      HolidayItem(fecha: '2026-12-25', nombre: 'Navidad', tipo: 'inamovible'),
    ]);

    test('registers all 13 PMTiles source-layers and parses every layer via StyleLayer.fromJson', () {
      final specs = buildParkingLayerJsonSpecs();
      final usedSourceLayers = <String>{};

      for (final spec in specs) {
        final layer = StyleLayer.fromJson(spec);
        expect(layer.id, spec['id']);
        final srcLayer = spec['source-layer'];
        if (srcLayer is String) {
          usedSourceLayers.add(srcLayer);
        }
      }

      for (final expected in allPmtilesSourceLayers) {
        expect(
          usedSourceLayers,
          contains(expected),
          reason: 'Missing PMTiles source-layer "$expected"',
        );
      }
    });

    test('computeDynamicColors toggles solid/dashed rules and colorblind palette accurately', () {
      // Monday 12:00 ART (ave & med active -> solid)
      final monNoon = artDateTimeToEpochMs('2026-12-28', '12:00');
      final monSnap = ParkingRegimeSnapshot.evaluate(
        startMs: monNoon,
        stayHours: 2,
        holidays: holidays,
      );
      final monPalette = computeDynamicColors(monSnap);
      expect(monPalette.aveDashed, isFalse);
      expect(monPalette.medDashed, isFalse);
      expect(monPalette.solidRules, containsAll([0, 1, 2, 3, 4, 5, 6]));
      expect(monPalette.dashedRules, isEmpty);
      expect(monPalette.free24Color, '#10b981');

      final cbPalette =
          computeDynamicColors(monSnap, colorblindFriendly: true);
      expect(cbPalette.free24Color, '#0072b2');
      expect(cbPalette.prohib24Color, '#d55e00');

      // Sunday 12:00 ART (ave & med inactive -> dashed)
      final sunNoon = artDateTimeToEpochMs('2026-12-27', '12:00');
      final sunSnap = ParkingRegimeSnapshot.evaluate(
        startMs: sunNoon,
        stayHours: 2,
        holidays: holidays,
      );
      final sunPalette = computeDynamicColors(sunSnap);
      expect(sunPalette.aveDashed, isTrue);
      expect(sunPalette.medDashed, isTrue);
      expect(sunPalette.solidRules, [0, 2, 4]);
      expect(sunPalette.dashedRules, [1, 3, 5, 6]);
    });

    test('buildLayerVisibilityMap reflects all LayerVisibility toggles', () {
      const hidden = LayerVisibility(
        veredas: false,
        busZones: false,
        garages: true,
        cajones: false,
        entornos: false,
        zonasRestringidas: false,
        extrasUrbanos: false,
        mapillary: true,
        ciclovias: false,
        metrobus: false,
        community: false,
      );
      final vis = buildLayerVisibilityMap(hidden);
      expect(vis['veredas-solid'], isFalse);
      expect(vis['veredas-dashed'], isFalse);
      expect(vis['paradas-zonas-line'], isFalse);
      expect(vis['garajes-circle'], isTrue);
      expect(vis['garajes-label'], isTrue);
      expect(vis['mapillary-signs-circle'], isTrue);
      expect(vis['entornos-circle'], isFalse);
      expect(vis['ferias-line-halo'], isFalse);
      expect(vis['ferias-line'], isFalse);
      expect(vis['ferias-label'], isFalse);
    });

    test('resolveSelectedFeature honors interactive layer priority and collects vereda context alerts', () {
      const tap = LngLat(-58.4027, -34.5917);

      // Even if veredas-solid appears first in list, paradas-zonas-line has higher priority
      final pickedBus = resolveSelectedFeature(
        tapLngLat: tap,
        hits: const [
          RenderedFeature(
            id: 1,
            layerId: 'veredas-solid',
            properties: {'id': 'v1', 'calle': 'AGUERO', 'rule': 5},
          ),
          RenderedFeature(
            id: 2,
            layerId: 'paradas-zonas-line',
            properties: {
              'calle': 'AGUERO',
              'altura': '1650',
              'barrio': 'Recoleta',
              'lineas': '12, 39',
            },
          ),
        ],
      );
      expect(pickedBus, isA<SelectedBusZone>());
      expect((pickedBus as SelectedBusZone).props.lineas, '12, 39');

      // Vereda hit collects contextual alerts (including ferias-line) and suppresses duplicate convivencia when conv > 0
      final pickedVereda = resolveSelectedFeature(
        tapLngLat: tap,
        hits: const [
          RenderedFeature(
            id: 10,
            layerId: 'veredas-solid',
            properties: {
              'id': 'v10',
              'calle': 'AGUERO',
              'alt': '1602 - 1700',
              'lado': 'D',
              'barrio': 'Recoleta',
              'rule': 5,
              'conv': 0,
            },
          ),
        ],
        contextHits: const [
          RenderedFeature(
            id: 20,
            layerId: 'entornos-circle',
            properties: {'kind': 'escuela', 'mly': 1},
          ),
          RenderedFeature(
            id: 21,
            layerId: 'vias-restringidas-line',
            properties: {'kind': 'convivencia'},
          ),
          RenderedFeature(
            id: 22,
            layerId: 'ferias-line',
            properties: {'kind': 'feria', 'horario': 'Mar 08:00-14:00'},
          ),
        ],
      );
      expect(pickedVereda, isA<SelectedVereda>());
      final ver = pickedVereda as SelectedVereda;
      expect(ver.props.calle, 'AGUERO');
      expect(ver.contextAlerts.length, 3);
      expect(ver.contextAlerts.first, contains('Escuela cercana con cartel'));
      expect(ver.contextAlerts[1], contains('convivencia'));
      expect(ver.contextAlerts[2], contains('Feria Barrial FIAB'));

      // Direct tap on ferias-line resolves to SelectedExtraUrbano(kind: 'feria')
      final pickedFeria = resolveSelectedFeature(
        tapLngLat: tap,
        hits: const [
          RenderedFeature(
            id: 30,
            layerId: 'ferias-line',
            properties: {
              'kind': 'feria',
              'nombre': 'FIAB 10',
              'direccion': 'AGUERO 1600',
              'horario': 'Mar 08:00-14:00',
            },
          ),
        ],
      );
      expect(pickedFeria, isA<SelectedExtraUrbano>());
      expect((pickedFeria as SelectedExtraUrbano).props.kind, ExtraUrbanoKind.feria);

      // Multi-layer overlap resolution returns all distinct features in priority order
      final allOverlap = resolveAllSelectedFeatures(
        tapLngLat: tap,
        hits: const [
          RenderedFeature(
            id: 1,
            layerId: 'veredas-solid',
            properties: {'id': 'v1', 'calle': 'AGUERO', 'rule': 5},
          ),
          RenderedFeature(
            id: 2,
            layerId: 'paradas-zonas-line',
            properties: {
              'calle': 'AGUERO',
              'altura': '1650',
              'barrio': 'Recoleta',
              'lineas': '12, 39',
            },
          ),
          RenderedFeature(
            id: 3,
            layerId: 'mapillary-signs-circle',
            properties: {
              'id': 'mly1',
              'cat': 'no_parking',
              'calle': 'AGUERO',
              'yr': 2025,
            },
          ),
        ],
      );
      expect(allOverlap.length, 3);
      expect(allOverlap[0], isA<SelectedMapillarySign>());
      expect(allOverlap[1], isA<SelectedBusZone>());
      expect(allOverlap[2], isA<SelectedVereda>());
      expect(cabaParkingMinZoom, 10.0);
      expect(cabaParkingMaxZoom, 15.0);
    });

    test('buildOfflineFallbackStyleJson produces valid MapLibre v8 JSON', () {
      final light =
          jsonDecode(buildOfflineFallbackStyleJson(darkMode: false)) as Map;
      final dark =
          jsonDecode(buildOfflineFallbackStyleJson(darkMode: true)) as Map;
      expect(light['version'], 8);
      expect(dark['version'], 8);
      expect((light['layers'] as List).length, 1);
      expect((dark['layers'] as List).length, 1);
    });

    test('stacks riesgo-hidrico critico above cuenca and uses 5-level theme-aware arbolado ramp', () {
      final lightSpecs = buildParkingLayerJsonSpecs(darkMode: false);
      final darkSpecs = buildParkingLayerJsonSpecs(darkMode: true);
      final lightIds = lightSpecs.map((s) => s['id'] as String).toList();

      final cuencaIdx = lightIds.indexOf('riesgo-hidrico-cuenca-fill');
      final monIdx = lightIds.indexOf('riesgo-hidrico-monitoreo-fill');
      final critIdx = lightIds.indexOf('riesgo-hidrico-critico-fill');
      expect(cuencaIdx, greaterThanOrEqualTo(0));
      expect(monIdx, greaterThan(cuencaIdx));
      expect(critIdx, greaterThan(monIdx));

      // Overlapping cuenca + monitoreo + critico hits must resolve critico first
      final tap = const LngLat(-58.43, -34.58);
      final ordered = resolveAllSelectedFeatures(
        tapLngLat: tap,
        hits: const [
          RenderedFeature(
            id: 1,
            layerId: 'riesgo-hidrico-cuenca-fill',
            properties: {'id': 'rh_1', 'kind': 'cuenca_hidrica', 'nombre': 'Cuenca'},
          ),
          RenderedFeature(
            id: 2,
            layerId: 'riesgo-hidrico-monitoreo-fill',
            properties: {'id': 'an_2', 'kind': 'sector_monitoreo', 'nombre': 'Monitoreo'},
          ),
          RenderedFeature(
            id: 3,
            layerId: 'riesgo-hidrico-critico-fill',
            properties: {'id': 'an_3', 'kind': 'sector_critico', 'nombre': 'Crítico'},
          ),
        ],
      );
      expect(ordered.length, 3);
      expect((ordered[0] as SelectedRiesgoHidrico).props.kind, 'sector_critico');
      expect((ordered[1] as SelectedRiesgoHidrico).props.kind, 'sector_monitoreo');
      expect((ordered[2] as SelectedRiesgoHidrico).props.kind, 'cuenca_hidrica');

      // Polygon exact-point hit-test set includes all stacked fill layers & arbolado
      expect(polygonInteractiveLayerIds, containsAll([
        'riesgo-hidrico-critico-fill',
        'riesgo-hidrico-monitoreo-fill',
        'riesgo-hidrico-cuenca-fill',
        'arbolado-riesgo-fill',
        'estadios-acarreo-fill',
      ]));

      // Arbolado fill uses 5 levels (niv 5, 4, 3, 2, default=1) and adapts to dark mode
      final lightArb = lightSpecs.firstWhere((s) => s['id'] == 'arbolado-riesgo-fill');
      final darkArb = darkSpecs.firstWhere((s) => s['id'] == 'arbolado-riesgo-fill');
      final lightColorExpr = (lightArb['paint'] as Map)['fill-color'] as List;
      final darkColorExpr = (darkArb['paint'] as Map)['fill-color'] as List;
      expect(lightColorExpr, containsAll([5, 4, 3, 2]));
      expect(darkColorExpr, containsAll([5, 4, 3, 2]));
      expect(darkColorExpr, isNot(equals(lightColorExpr)));
    });
  });

  group('LocationService native MethodChannel bridge', () {
    const channel = MethodChannel(LocationService.methodChannelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('getCurrentLocation feeds GPS timestamp into OfficialClockService', () async {
      const gpsEpoch = 1798505000000;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'hasLocationPermission':
            return false;
          case 'requestLocationPermission':
            return true;
          case 'isLocationEnabled':
            return true;
          case 'getCurrentLocation':
            return <String, Object?>{
              'lat': -34.5917,
              'lng': -58.4027,
              'accuracyMeters': 12.5,
              'timestampMs': gpsEpoch,
              'provider': 'fused',
            };
          default:
            return null;
        }
      });

      final clock = OfficialClockService(
        apiBaseUrl: '',
        monotonicNowMs: () => 1000,
        wallClockNowMs: () => gpsEpoch - 1000,
      );
      final svc = LocationService(clockService: clock);

      final res = await svc.getCurrentLocation();
      expect(res.status, LocationRequestStatus.success);
      expect(res.fix?.lat, -34.5917);
      expect(res.fix?.lng, -58.4027);
      expect(clock.status.source, ClockSource.gps);
      expect(clock.getOfficialNowMs(), gpsEpoch);
    });

    test('getCurrentLocation prompts to enable device location and immediately acquires fix when accepted', () async {
      const gpsEpoch = 1798506000000;
      var promptedEnable = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'hasLocationPermission':
            return true;
          case 'isLocationEnabled':
            return false;
          case 'requestEnableLocation':
            promptedEnable = true;
            return true;
          case 'getCurrentLocation':
            return <String, Object?>{
              'lat': -34.6037,
              'lng': -58.3816,
              'accuracyMeters': 10.0,
              'timestampMs': gpsEpoch,
              'provider': 'fused',
            };
          default:
            return null;
        }
      });

      final svc = LocationService();
      final res = await svc.getCurrentLocation();
      expect(promptedEnable, isTrue);
      expect(res.status, LocationRequestStatus.success);
      expect(res.fix?.lat, -34.6037);
    });

    test('getCurrentLocation returns locationDisabled when user declines activation prompt', () async {
      var promptedEnable = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'hasLocationPermission':
            return true;
          case 'isLocationEnabled':
            return false;
          case 'requestEnableLocation':
            promptedEnable = true;
            return false;
          default:
            return null;
        }
      });

      final svc = LocationService();
      final res = await svc.getCurrentLocation();
      expect(promptedEnable, isTrue);
      expect(res.status, LocationRequestStatus.locationDisabled);
    });

    test('getCurrentLocation reports permissionDenied cleanly', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => false);

      final svc = LocationService();
      final res = await svc.getCurrentLocation();
      expect(res.status, LocationRequestStatus.permissionDenied);
    });
  });

  group('ParkingHomeScreen interactive Phase 2 controls', () {
    testWidgets('toggles layers, switches light/dark theme, centers GPS, and shows selected vereda card', (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('es', 'AR');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      SharedPreferences.setMockInitialValues({
        'baquia_legal_disclaimer_accepted_v1': true,
      });

      bool? observedDarkMode;
      LayerVisibility? observedLayers;
      LngLat? observedUserLocation;
      LngLat? flewTo;
      ValueChanged<List<SelectedFeature>>? triggerSelectAll;

      final fakeFix = const GpsFix(
        lat: -34.6037,
        lng: -58.3816,
        accuracyMeters: 8.0,
        timestampMs: 1798510000000,
        provider: 'gps',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
            offlineDataLoaderProvider.overrideWithValue(
              _FakeOfflineDataLoader(),
            ),
            locationServiceProvider.overrideWith(
              (ref) => _FakeLocationService(
                LocationResult(
                  status: LocationRequestStatus.success,
                  fix: fakeFix,
                ),
                clockService: ref.watch(officialClockServiceProvider),
              ),
            ),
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
              observedDarkMode = darkMode;
              observedLayers = layers;
              observedUserLocation = userLocation;
              triggerSelectAll = onSelectFeatures;
              onMapReady(
                ParkingMapHandle((lng, lat, {double zoom = 16.0}) async {
                  flewTo = LngLat(lng, lat);
                }),
              );
              return const SizedBox.expand(key: ValueKey('mock-map'));
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Initial state
      expect(observedDarkMode, isFalse);
      expect(observedLayers?.garages, isFalse);

      // Toggle a layer chip ("Garajes (P)")
      await tester.tap(find.text('Garajes (P)'));
      await tester.pumpAndSettle();
      expect(observedLayers?.garages, isTrue);

      // Toggle dark mode
      await tester.tap(find.byTooltip('Cambiar a mapa oscuro'));
      await tester.pumpAndSettle();
      expect(observedDarkMode, isTrue);

      // Center on GPS
      await tester.tap(find.byTooltip('Centrar en mi ubicación'));
      await tester.pumpAndSettle();
      expect(observedUserLocation, const LngLat(-58.3816, -34.6037));
      expect(flewTo, const LngLat(-58.3816, -34.6037));

      // Simulate tapping an overlapping Bus Stop + Metered Vereda on the map
      triggerSelectAll?.call([
        SelectedBusZone(
          const LngLat(-58.4027, -34.5917),
          BusZoneProps.fromMap({
            'calle': 'AGUERO',
            'altura': '1650',
            'barrio': 'Recoleta',
            'lineas': '12, 39',
            'verif': 'mly_osm',
          }),
        ),
        SelectedVereda(
          const LngLat(-58.4027, -34.5917),
          VeredaProps.fromMap({
            'id': 'v42',
            'calle': 'AGUERO',
            'alt': '1602 - 1700',
            'lado': 'D',
            'barrio': 'Recoleta',
            'rule': 5,
          }),
          contextAlerts: const [
            'Escuela cercana (±10 m en horario escolar · verificá Sube y Baja)',
            'Banco cercano (±10 m Lun–Vie 10–15 h · sin detención)',
            'Feria Barrial FIAB cercana (Mar 08:00-14:00)',
          ],
        ),
      ]);
      await tester.pumpAndSettle();

      // Shows highest-priority overlapping item first (Bus Zone) and switcher pills
      expect(find.text('Parada de colectivo (±10 m)'), findsOneWidget);
      expect(find.text('Vereda der.'), findsOneWidget);

      // Switch to overlapping Vereda via switcher chip
      await tester.tap(find.text('Vereda der.'));
      await tester.pumpAndSettle();

      expect(find.text('Vereda · Mano der.'), findsOneWidget);
      expect(find.text('Agüero 1602 - 1700 · Recoleta'), findsOneWidget);
      expect(find.text('Blinkay: Agüero 1652'), findsOneWidget);
      // 3rd alert is hidden in compact mode until expanded
      expect(find.textContaining('Feria Barrial FIAB'), findsNothing);

      // Maximize popup -> all 3 alerts & extra metadata become visible
      await tester.tap(find.byTooltip('Ampliar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Feria Barrial FIAB'), findsOneWidget);
      expect(find.textContaining('Regla base:'), findsOneWidget);
      expect(find.byTooltip('Contraer'), findsOneWidget);

      // Minimize back
      await tester.tap(find.byTooltip('Contraer'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Ampliar'), findsOneWidget);

      // Close card
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Blinkay: Agüero 1652'), findsNothing);

      // Cajón card uses unified element title and preserves full formatted address with house number
      triggerSelectAll?.call([
        SelectedCajon(
          const LngLat(-58.4091, -34.6052),
          CajonProps.fromMap({
            'kind': 'carga_descarga',
            'label': 'ANCHORENA, TOMAS MANUEL DE, DR. 439',
            'calle': 'ANCHORENA, TOMAS MANUEL DE, DR.',
            'barrio': 'BALVANERA',
            'horario': 'Lun–Vie 08:00–20:00 h',
          }),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Cajón Azul (Carga y Descarga)'), findsOneWidget);
      expect(
        find.text('Dr. Tomás Manuel de Anchorena 439 · Balvanera'),
        findsOneWidget,
      );

      // Close card
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      // Garage card strips raw inverted GCBA street from title and shows clean address in subtitle
      triggerSelectAll?.call([
        SelectedGarage(
          const LngLat(-58.412, -34.609),
          GarageProps.fromMap({
            'nombre': 'Garage PERON, JUAN DOMINGO, TTE. GENERAL 3389',
            'dir': 'PERON, JUAN DOMINGO, TTE. GENERAL 3389',
            'barrio': 'ALMAGRO',
            'tipo': 'Garage comercial',
          }),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Garaje comercial'), findsOneWidget);
      expect(
        find.text('Tte. Gral. Juan Domingo Perón 3389 · Almagro'),
        findsOneWidget,
      );

      // Close card
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      // Entorno card translates raw sched='school' and humanizes inverted GCBA street name
      triggerSelectAll?.call([
        SelectedEntorno(
          const LngLat(-58.4027, -34.5917),
          EntornoProps.fromMap({
            'kind': 'escuela',
            'nombre': 'INSTITUTO ARCANGEL SAN MIGUEL',
            'dir': 'Anchorena, Tomas Manuel De, Dr. 441',
            'barrio': 'Balvanera',
            'sched': 'school',
            'rad': 10,
          }),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Instituto Arcángel San Miguel'), findsOneWidget);
      expect(
        find.text('Dr. Tomás Manuel de Anchorena 441 · Balvanera'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Ampliar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Horario escolar hábil'), findsOneWidget);
      expect(find.text('school'), findsNothing);

      // Close card and open Legend sheet via top-right Legend button
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ver leyenda y opciones'));
      await tester.pumpAndSettle();
      expect(find.text('Leyenda y capas CABA'), findsOneWidget);
      expect(find.text('Resaltar elemento seleccionado'), findsOneWidget);

      // Selection border colors, linear vereda filter fallback without id, and empty-alt single-segment guard
      expect(selectionBorderHex(false), '#0f172a');
      expect(selectionBorderHex(true), '#ffffff');
      final noIdNumberedFilterJson = buildVeredaSelectionFilter(
        SelectedVereda(
          const LngLat(-58.4027, -34.5917),
          VeredaProps.fromMap({
            'calle': 'GOMEZ, VALENTIN',
            'alt': '3101 - 3199',
            'lado': 'I',
            'barrio': 'BALVANERA',
            'rule': 5,
          }),
        ),
      ).toJson() as List<Object?>;
      expect(noIdNumberedFilterJson.first, 'all');
      expect(noIdNumberedFilterJson.length, greaterThanOrEqualTo(4));

      // Unnumbered vereda (alt == '') must NEVER match whole street via vector filter;
      // instead it emits its exact LineString geometry into the GeoJSON source.
      final emptyAltVereda = SelectedVereda(
        const LngLat(-58.42122, -34.61067),
        VeredaProps.fromMap({
          'calle': 'MEDRANO AV.',
          'alt': '',
          'lado': 'I',
          'barrio': 'Almagro',
          'rule': 1,
        }),
        geometry: const {
          'type': 'LineString',
          'coordinates': [
            [-58.4212, -34.6105],
            [-58.4213, -34.6109],
          ],
        },
      );
      final emptyAltFilterJson =
          buildVeredaSelectionFilter(emptyAltVereda).toJson() as List<Object?>;
      expect(emptyAltFilterJson.last, '__none__');
      final geoData = buildSelectedFeatureCollection(
        emptyAltVereda,
        enabled: true,
      );
      expect(geoData, isA<GeoJsonData>());

      expect(
        formatCabaAddress('Gomez, Valentin 3163'),
        'Valentín Gómez 3163',
      );
      expect(
        formatCabaAddress('JUSTO, JUAN B. AV. 1350'),
        'Av. Juan B. Justo 1350',
      );
      expect(
        formatCabaAddress('Alvear, Marcelo T. De1705'),
        'Marcelo T. de Alvear 1705',
      );
      expect(
        formatCabaAddress('209 Misiones & Alsina, Adolfo'),
        'Misiones 209 y Adolfo Alsina',
      );
      expect(
        formatCabaAddress('Cerrito 900, entre Paraguay y Alvear, Marcelo T. de'),
        'Cerrito 900, entre Paraguay y Marcelo T. de Alvear',
      );
      expect(
        resolveCajonAddress('Cajón Motos', 'PELLEGRINI, CARLOS'),
        'Carlos Pellegrini',
      );
      expect(
        formatCabaStreetName('11 DE SEPTIEMBRE DE 1888'),
        '11 de Septiembre de 1888',
      );
      expect(
        formatFeriaWeeklySchedule(dow: 2, h0: 480, h1: 840, dia: 'Martes'),
        'Todos los martes · 08:00–14:00 h',
      );
      expect(
        formatFeriaWeeklySchedule(dow: -1, horario: 'Evento mensual'),
        'Evento mensual',
      );
    });

    testWidgets('hiding a selected layer clears selection/popup, chips show inline swatches, and GPS button clears Android nav bar', (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('es', 'AR');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      SharedPreferences.setMockInitialValues({
        'baquia_legal_disclaimer_accepted_v1': true,
      });

      SelectedFeature? observedSelected;
      LayerVisibility? observedLayers;
      ValueChanged<List<SelectedFeature>>? triggerSelectAll;

      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 32, bottom: 48);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
            offlineDataLoaderProvider.overrideWithValue(
              _FakeOfflineDataLoader(),
            ),
            locationServiceProvider.overrideWith(
              (ref) => _FakeLocationService(
                const LocationResult(
                  status: LocationRequestStatus.permissionDenied,
                ),
                clockService: ref.watch(officialClockServiceProvider),
              ),
            ),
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
              observedSelected = selectedFeature;
              observedLayers = layers;
              triggerSelectAll = onSelectFeatures;
              return const SizedBox.expand(key: ValueKey('mock-map'));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Inline legend swatches appear directly beside layer chips & Legend button stays visible
      expect(find.byKey(const ValueKey('layer-swatch-veredas')), findsOneWidget);
      expect(find.byKey(const ValueKey('layer-swatch-busZones')), findsOneWidget);
      expect(find.byTooltip('Ver leyenda y opciones'), findsOneWidget);

      // 2. GPS button sits completely above the 48dp Android bottom navigation bar AND above the legal attribution pill
      final gpsRect = tester.getRect(find.byTooltip('Centrar en mi ubicación'));
      final attrRect = tester.getRect(
        find.text('Datos: GCBA · OpenStreetMap · Mapillary (CC BY-SA 4.0)'),
      );
      expect(gpsRect.bottom, lessThanOrEqualTo(820.0 - 48.0));
      expect(gpsRect.bottom, lessThan(attrRect.top));

      // 3. Selecting a Cajón then toggling OFF "Cajones/Taxis" clears both map selection and popup card
      triggerSelectAll?.call([
        SelectedCajon(
          const LngLat(-58.4885, -34.57808),
          CajonProps.fromMap({
            'kind': 'carga_descarga',
            'label': 'OLAZABAL AV. 5344',
            'calle': 'OLAZABAL AV.',
            'barrio': 'Villa Urquiza',
            'horario': 'Lun-Vie 8-20 / Sab 8-13',
          }),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(observedSelected, isA<SelectedCajon>());
      expect(find.text('Cajón Azul (Carga y Descarga)'), findsOneWidget);

      // Scroll horizontal layer bar until "Cajones/Taxis" is onscreen and tap it
      await tester.scrollUntilVisible(
        find.text('Cajones/Taxis'),
        150,
        scrollable: find.descendant(
          of: find.byType(LayerChipsBar),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(find.text('Cajones/Taxis'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cajones/Taxis'));
      await tester.pumpAndSettle();
      expect(observedLayers?.cajones, isFalse);
      expect(observedSelected, isNull);
      expect(find.text('Cajón Azul (Carga y Descarga)'), findsNothing);

      // 4. Selecting a non-alert Vereda and checking isSelectedFeatureVisibleInLayers under onlyMapillaryAlerts
      final normalVer = SelectedVereda(
        const LngLat(-58.4027, -34.5917),
        VeredaProps.fromMap({
          'calle': 'AGUERO',
          'alt': '1602 - 1700',
          'lado': 'D',
          'barrio': 'Recoleta',
          'rule': 0,
          'mcnf': 0,
        }),
      );
      expect(
        isSelectedFeatureVisibleInLayers(
          normalVer,
          const LayerVisibility(veredas: true, onlyMapillaryAlerts: true),
        ),
        isFalse,
      );
    });
  });
}
