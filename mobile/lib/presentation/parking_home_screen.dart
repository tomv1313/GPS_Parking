import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/preferences_repository.dart';
import '../domain/parking_rules.dart';
import '../services/location_service.dart';
import 'map/parking_map_style.dart';
import 'providers/parking_providers.dart';
import 'widgets/layer_chips_bar.dart';
import 'widgets/parking_legend_sheet.dart';
import 'widgets/parking_map_widget.dart';
import 'widgets/selection_summary_card.dart';

typedef ParkingMapBuilder = Widget Function(
  BuildContext context, {
  required String pmtilesSourceUrl,
  required bool darkMode,
  required MapViewport initialView,
  required LayerVisibility layers,
  required ParkingRegimeSnapshot regimeSnapshot,
  required SelectedFeature? selectedFeature,
  required LngLat? userLocation,
  required ValueChanged<SelectedFeature?> onSelectFeature,
  required ValueChanged<List<SelectedFeature>> onSelectFeatures,
  required ValueChanged<MapViewport> onViewportChanged,
  required ValueChanged<ParkingMapHandle> onMapReady,
  required ValueChanged<bool> onOfflineFallbackChanged,
});

class ParkingHomeScreen extends ConsumerStatefulWidget {
  const ParkingHomeScreen({
    super.key,
    this.mapBuilder,
  });

  /// Optional builder override so widget tests can exercise the full screen
  /// chrome (chips, theme toggle, GPS button, selection card) without native
  /// OpenGL/MapLibre rendering.
  final ParkingMapBuilder? mapBuilder;

  @override
  ConsumerState<ParkingHomeScreen> createState() => _ParkingHomeScreenState();
}

class _ParkingHomeScreenState extends ConsumerState<ParkingHomeScreen>
    with WidgetsBindingObserver {
  PreferencesRepository? _prefsRepo;
  ParkingMapHandle? _mapHandle;
  StreamSubscription<GpsFix>? _locationSub;
  Timer? _clockTickTimer;

  String? _pmtilesUrl;
  String? _initError;
  bool _offlineBasemapFallback = false;

  MapViewport _initialView = defaultCabaView;
  LayerVisibility _layers = const LayerVisibility();
  Map<String, String> _holidays = const {};
  int _stayHours = 2;
  int _nowMs = DateTime.now().millisecondsSinceEpoch;
  List<SelectedFeature> _tappedFeatures = const [];
  int _selectedFeatureIndex = 0;
  bool _selectionCardExpanded = false;
  bool _highlightSelected = true;
  LngLat? _userLocation;
  bool _locating = false;

  SelectedFeature? get _selectedFeature {
    if (_tappedFeatures.isEmpty) return null;
    final idx = _selectedFeatureIndex.clamp(0, _tappedFeatures.length - 1);
    return _tappedFeatures[idx];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
    _scheduleNextMinuteTick();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTickTimer?.cancel();
    _locationSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final clock = ref.read(officialClockServiceProvider);
      if (mounted) {
        setState(() => _nowMs = clock.getOfficialNowMs());
      }
      _scheduleNextMinuteTick();
      unawaited(
        clock.syncOfficialClockIfStale(minIntervalMs: 10 * 60000).then((_) {
          if (mounted) {
            setState(() => _nowMs = clock.getOfficialNowMs());
          }
        }),
      );
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _clockTickTimer?.cancel();
      _clockTickTimer = null;
    }
  }

  void _scheduleNextMinuteTick() {
    _clockTickTimer?.cancel();
    final clock = ref.read(officialClockServiceProvider);
    final now = clock.getOfficialNowMs();
    final remainder = now % 60000;
    final delayMs = (60000 - remainder + 150).clamp(1000, 61000);
    _clockTickTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      final refreshed = ref.read(officialClockServiceProvider).getOfficialNowMs();
      setState(() => _nowMs = refreshed);
      _scheduleNextMinuteTick();
    });
  }

  Future<void> _bootstrap() async {
    final pmtiles = ref.read(localPmtilesProvider);
    final loader = ref.read(offlineDataLoaderProvider);
    final clock = ref.read(officialClockServiceProvider);

    try {
      final results = await Future.wait<Object?>([
        pmtiles.ensureReady(),
        loader.loadHolidayMap().catchError((_) => const <String, String>{}),
        PreferencesRepository.open()
            .then<PreferencesRepository?>((repo) => repo)
            .catchError((_) => null),
      ]);

      final pmtilesUrl = results[0]! as String;
      final holidayMap = results[1]! as Map<String, String>;
      final prefsRepo = results[2] as PreferencesRepository?;
      final stored = prefsRepo?.load() ?? const StoredPreferences();

      if (!mounted) return;

      if (stored.darkMode != null) {
        ref.read(darkModeProvider.notifier).setDarkMode(stored.darkMode!);
      }

      setState(() {
        _prefsRepo = prefsRepo;
        _pmtilesUrl = pmtilesUrl;
        _holidays = holidayMap;
        _initialView = stored.mapView ?? defaultCabaView;
        _stayHours = stored.stayHours ?? 2;
        _highlightSelected = stored.highlightSelectedElement ?? true;
        _nowMs = clock.getOfficialNowMs();
      });

      // Kick off non-blocking official clock sync (degrades cleanly offline).
      unawaited(
        clock.syncOfficialClockIfStale().then((_) {
          if (mounted) {
            setState(() => _nowMs = clock.getOfficialNowMs());
          }
        }),
      );

      // If foreground location permission was already granted previously and
      // location is enabled, start listening quietly to show the blue dot.
      final locationSvc = ref.read(locationServiceProvider);
      if (await locationSvc.hasPermission() &&
          await locationSvc.isLocationEnabled()) {
        _startLocationStream();
      }
    } catch (err) {
      if (!mounted) return;
      setState(() => _initError = err.toString());
    }
  }

  void _startLocationStream() {
    if (_locationSub != null) return;
    final locationSvc = ref.read(locationServiceProvider);
    final clock = ref.read(officialClockServiceProvider);
    _locationSub = locationSvc.watchLocation().listen(
      (fix) {
        if (!mounted) return;
        setState(() {
          _userLocation = LngLat(fix.lng, fix.lat);
          _nowMs = clock.getOfficialNowMs();
        });
      },
      onError: (_) {},
    );
  }

  Future<void> _handleCenterOnGps() async {
    if (_locating) return;
    setState(() => _locating = true);

    final locationSvc = ref.read(locationServiceProvider);
    final clock = ref.read(officialClockServiceProvider);

    try {
      final res = await locationSvc.getCurrentLocation(
        requestPermissionIfNeeded: true,
        promptEnableIfDisabled: true,
      );
      if (!mounted) return;

      if (res.status == LocationRequestStatus.success && res.fix != null) {
        final fix = res.fix!;
        setState(() {
          _userLocation = LngLat(fix.lng, fix.lat);
          _nowMs = clock.getOfficialNowMs();
        });
        _startLocationStream();
        await _mapHandle?.flyTo(fix.lng, fix.lat, zoom: 16.2);
      } else if (res.message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res.message!),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _locating = false);
      }
    }
  }

  void _handleToggleDarkMode() {
    final next = !ref.read(darkModeProvider);
    ref.read(darkModeProvider.notifier).setDarkMode(next);
    unawaited(_prefsRepo?.savePatch(StoredPreferences(darkMode: next)));
  }

  void _handleToggleLayer(LayerChipKey chip) {
    setState(() {
      var nextLayers = _layers.toggle(chip);
      if (chip == LayerChipKey.onlyMapillaryAlerts &&
          nextLayers.onlyMapillaryAlerts) {
        nextLayers = nextLayers.copyWith(veredas: true);
      }
      _layers = nextLayers;

      final current = _selectedFeature;
      if (current != null &&
          !isSelectedFeatureVisibleInLayers(current, nextLayers)) {
        _tappedFeatures = const [];
        _selectedFeatureIndex = 0;
        _selectionCardExpanded = false;
      } else if (_tappedFeatures.isNotEmpty) {
        final filtered = _tappedFeatures
            .where((f) => isSelectedFeatureVisibleInLayers(f, nextLayers))
            .toList(growable: false);
        if (filtered.isEmpty) {
          _tappedFeatures = const [];
          _selectedFeatureIndex = 0;
          _selectionCardExpanded = false;
        } else {
          final nextIdx = current != null ? filtered.indexOf(current) : 0;
          _tappedFeatures = filtered;
          _selectedFeatureIndex = nextIdx >= 0 ? nextIdx : 0;
        }
      }
    });
  }

  void _handleViewportChanged(MapViewport view) {
    unawaited(_prefsRepo?.savePatch(StoredPreferences(mapView: view)));
  }

  void _handleSelectSingleFeature(SelectedFeature? feat) {
    setState(() {
      if (feat == null) {
        _tappedFeatures = const [];
        _selectedFeatureIndex = 0;
        _selectionCardExpanded = false;
      } else {
        _tappedFeatures = [feat];
        _selectedFeatureIndex = 0;
      }
    });
  }

  void _handleSelectFeatures(List<SelectedFeature> features) {
    setState(() {
      _tappedFeatures = features;
      _selectedFeatureIndex = 0;
      if (features.isEmpty) {
        _selectionCardExpanded = false;
      }
    });
  }

  Widget _buildMap(bool darkMode, ParkingRegimeSnapshot regime) {
    final url = _pmtilesUrl!;
    if (widget.mapBuilder != null) {
      return widget.mapBuilder!(
        context,
        pmtilesSourceUrl: url,
        darkMode: darkMode,
        initialView: _initialView,
        layers: _layers,
        regimeSnapshot: regime,
        selectedFeature: _selectedFeature,
        userLocation: _userLocation,
        onSelectFeature: _handleSelectSingleFeature,
        onSelectFeatures: _handleSelectFeatures,
        onViewportChanged: _handleViewportChanged,
        onMapReady: (handle) => _mapHandle = handle,
        onOfflineFallbackChanged: (offline) {
          if (mounted) setState(() => _offlineBasemapFallback = offline);
        },
      );
    }

    return ParkingMapWidget(
      pmtilesSourceUrl: url,
      darkMode: darkMode,
      initialView: _initialView,
      layers: _layers,
      regimeSnapshot: regime,
      selectedFeature: _selectedFeature,
      highlightSelectedElement: _highlightSelected,
      userLocation: _userLocation,
      onSelectFeature: (_) {},
      onSelectFeatures: _handleSelectFeatures,
      onViewportChanged: _handleViewportChanged,
      onMapReady: (handle) => _mapHandle = handle,
      onOfflineFallbackChanged: (offline) {
        if (mounted) setState(() => _offlineBasemapFallback = offline);
      },
    );
  }

  void _handleToggleHighlightSelected(bool next) {
    setState(() => _highlightSelected = next);
    unawaited(
      _prefsRepo?.savePatch(
        StoredPreferences(highlightSelectedElement: next),
      ),
    );
  }

  void _openLegendSheet(bool darkMode, ParkingRegimeSnapshot regime) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor:
          darkMode ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return ParkingLegendSheet(
              layers: _layers,
              regimeSnapshot: regime,
              nowMs: _nowMs,
              darkMode: darkMode,
              highlightSelected: _highlightSelected,
              onHighlightSelectedChanged: (next) {
                _handleToggleHighlightSelected(next);
                setSheetState(() {});
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final darkMode = ref.watch(darkModeProvider);
    final regime = ParkingRegimeSnapshot.evaluate(
      startMs: _nowMs,
      stayHours: _stayHours,
      holidays: _holidays,
    );

    if (_initError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  'No se pudo inicializar el mapa offline',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  _initError!,
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          if (_pmtilesUrl == null)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(
                    'Preparando mapa offline CABA…',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            )
          else
            Positioned.fill(child: _buildMap(darkMode, regime)),

          // Top header bar + horizontal 12-layer chips strip
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _BrandPill(
                              nowMs: _nowMs,
                              offlineBasemap: _offlineBasemapFallback,
                              isDark: darkMode,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _RoundMapButton(
                          icon: Icons.legend_toggle_rounded,
                          tooltip: 'Ver leyenda y opciones',
                          isDark: darkMode,
                          onPressed: () => _openLegendSheet(darkMode, regime),
                        ),
                        const SizedBox(width: 6),
                        _RoundMapButton(
                          icon: darkMode
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                          tooltip: darkMode
                              ? 'Cambiar a mapa claro'
                              : 'Cambiar a mapa oscuro',
                          isDark: darkMode,
                          onPressed: _handleToggleDarkMode,
                        ),
                      ],
                    ),
                  ),
                  LayerChipsBar(
                    layers: _layers,
                    regimeSnapshot: regime,
                    onToggle: _handleToggleLayer,
                  ),
                ],
              ),
            ),
          ),

          // Bottom area: right-hand CABA/GPS buttons (above card & attribution),
          // expandable selected feature card, and mandatory legal attribution.
          // Everything sits inside SafeArea(top: false) so Android 3-button or
          // gesture navigation bars never clip the GPS button.
          Positioned(
            key: const ValueKey('map-bottom-overlay'),
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_selectionCardExpanded)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12, bottom: 10),
                        child: Column(
                          key: const ValueKey('map-right-controls'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _RoundMapButton(
                              icon: Icons.location_city_rounded,
                              tooltip: 'Centrar en CABA',
                              isDark: darkMode,
                              onPressed: () {
                                _mapHandle?.flyTo(
                                  defaultCabaView.lng,
                                  defaultCabaView.lat,
                                  zoom: defaultCabaView.zoom,
                                );
                              },
                            ),
                            const SizedBox(height: 8),
                            _RoundMapButton(
                              icon: Icons.my_location_rounded,
                              tooltip: 'Centrar en mi ubicación',
                              isDark: darkMode,
                              loading: _locating,
                              highlighted: _userLocation != null,
                              onPressed: _handleCenterOnGps,
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_selectedFeature != null)
                    SelectionSummaryCard(
                      feature: _selectedFeature!,
                      overlappingFeatures: _tappedFeatures,
                      selectedIndex: _selectedFeatureIndex,
                      onSelectIndex: (idx) =>
                          setState(() => _selectedFeatureIndex = idx),
                      onExpandedChanged: (expanded) =>
                          setState(() => _selectionCardExpanded = expanded),
                      nowMs: _nowMs,
                      stayHours: _stayHours,
                      holidays: _holidays,
                      onClose: () => _handleSelectFeatures(const []),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: darkMode
                              ? const Color(0xCC0F172A)
                              : const Color(0xCCFFFFFF),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Datos: GCBA · OpenStreetMap · Mapillary (CC BY-SA 4.0)',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandPill extends StatelessWidget {
  const _BrandPill({
    required this.nowMs,
    required this.offlineBasemap,
    required this.isDark,
  });

  final int nowMs;
  final bool offlineBasemap;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 2,
      color: isDark ? const Color(0xE60F172A) : const Color(0xF2FFFFFF),
      shape: StadiumBorder(
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.local_parking_rounded,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Baquía Estacionar',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${fmtArtDayTag(nowMs)} ${fmtArtHM(nowMs)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (offlineBasemap) ...[
              const SizedBox(width: 6),
              const Icon(
                Icons.cloud_off_rounded,
                size: 14,
                color: Color(0xFFF97316),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RoundMapButton extends StatelessWidget {
  const _RoundMapButton({
    required this.icon,
    required this.tooltip,
    required this.isDark,
    required this.onPressed,
    this.loading = false,
    this.highlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final bool isDark;
  final VoidCallback onPressed;
  final bool loading;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 3,
      shape: const CircleBorder(),
      color: isDark ? const Color(0xE60F172A) : const Color(0xF5FFFFFF),
      child: IconButton(
        tooltip: tooltip,
        onPressed: loading ? null : onPressed,
        icon: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                icon,
                size: 20,
                color: highlighted
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
              ),
      ),
    );
  }
}
