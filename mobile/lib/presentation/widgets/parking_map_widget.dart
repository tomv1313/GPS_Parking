import 'dart:async';

import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/preferences_repository.dart';
import '../../domain/parking_rules.dart';
import '../../services/local_pmtiles_provider.dart';
import '../../services/parking_routing_service.dart';
import '../map/parking_map_style.dart';

class ParkingMapHandle {
  ParkingMapHandle(this._flyTo, [this._resetNorth, this._fitBounds]);

  final Future<void> Function(double lng, double lat, {double zoom}) _flyTo;
  final Future<void> Function()? _resetNorth;
  final Future<void> Function(
    double west,
    double south,
    double east,
    double north,
  )? _fitBounds;

  Future<void> flyTo(double lng, double lat, {double zoom = 16.0}) {
    return _flyTo(lng, lat, zoom: zoom);
  }

  Future<void> resetNorth() async {
    await _resetNorth?.call();
  }

  Future<void> fitBounds(
    double west,
    double south,
    double east,
    double north,
  ) async {
    if (_fitBounds != null) {
      await _fitBounds(west, south, east, north);
    } else {
      await _flyTo((west + east) / 2, (south + north) / 2, zoom: 15.0);
    }
  }
}

/// Interactive MapLibre native map displaying all offline CABA parking
/// layers from `caba_estacionamiento.pmtiles` over OpenFreeMap Positron / Dark
/// (with seamless offline fallback), dynamic regime coloring, foreground GPS
/// marker, Resident MiBA 300m circle, and tap selection.
class ParkingMapWidget extends StatefulWidget {
  const ParkingMapWidget({
    super.key,
    required this.pmtilesSourceUrl,
    required this.darkMode,
    required this.initialView,
    required this.layers,
    required this.regimeSnapshot,
    required this.onSelectFeature,
    this.onSelectFeatures,
    this.selectedFeature,
    this.userLocation,
    this.searchAnchor,
    this.nearbyCenter,
    this.nearbyRadiusMeters,
    this.residentMibaCenter,
    this.mapOrientation = MapOrientation.northUp,
    this.activeSession,
    this.activeRoute,
    this.reports = const [],
    this.reportPickMode = false,
    this.onPickReportLocation,
    this.colorblindFriendly = false,
    this.highlightSelectedElement = true,
    this.reducedMotion = false,
    this.mapPadding = EdgeInsets.zero,
    this.onViewportChanged,
    this.onMapReady,
    this.onOfflineFallbackChanged,
  });

  final String pmtilesSourceUrl;
  final bool darkMode;
  final MapViewport initialView;
  final LayerVisibility layers;
  final ParkingRegimeSnapshot regimeSnapshot;
  final SelectedFeature? selectedFeature;
  final LngLat? userLocation;
  final LngLat? searchAnchor;
  final LngLat? nearbyCenter;
  final int? nearbyRadiusMeters;
  final LngLat? residentMibaCenter;
  final MapOrientation mapOrientation;
  final ParkingSession? activeSession;
  final ParkingRouteResult? activeRoute;
  final List<SignReport> reports;
  final bool reportPickMode;
  final void Function(LngLat point, VeredaProps? prefillVereda)?
      onPickReportLocation;
  final bool colorblindFriendly;
  final bool highlightSelectedElement;
  final bool reducedMotion;
  final EdgeInsets mapPadding;
  final ValueChanged<SelectedFeature?> onSelectFeature;
  final ValueChanged<List<SelectedFeature>>? onSelectFeatures;
  final ValueChanged<MapViewport>? onViewportChanged;
  final ValueChanged<ParkingMapHandle>? onMapReady;
  final ValueChanged<bool>? onOfflineFallbackChanged;

  @override
  State<ParkingMapWidget> createState() => _ParkingMapWidgetState();
}

class _ParkingMapWidgetState extends State<ParkingMapWidget> {
  MapController? _controller;
  StyleController? _style;
  bool _styleReady = false;
  bool _usingOfflineFallback = false;
  Timer? _moveDebounce;

  late final CameraUpdate _initialCamera;
  String? _lastRegimeKey;
  Map<String, bool> _lastLayerVis = const {};

  @override
  void initState() {
    super.initState();
    _initialCamera = CameraUpdate.position(
      center: Geographic(
        lon: widget.initialView.lng,
        lat: widget.initialView.lat,
      ),
      zoom: widget.initialView.zoom,
    );
  }

  @override
  void dispose() {
    _moveDebounce?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ParkingMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.darkMode != widget.darkMode) {
      // Changing MapOptions.style triggers a fresh style load in MapLibreMap.
      _styleReady = false;
      _style = null;
      _lastRegimeKey = null;
      _lastLayerVis = const {};
      return;
    }

    if (!_styleReady || _style == null) return;

    final nextRegimeKey = widget.regimeSnapshot.styleKey(
      onlyMapillaryAlerts: widget.layers.onlyMapillaryAlerts,
      colorblindFriendly: widget.colorblindFriendly,
    );
    if (nextRegimeKey != _lastRegimeKey) {
      _syncRegimeStyle(_style!);
    }

    if (oldWidget.layers != widget.layers) {
      _syncLayerVisibility(_style!, forceAll: false);
    }

    if (oldWidget.selectedFeature != widget.selectedFeature ||
        oldWidget.highlightSelectedElement != widget.highlightSelectedElement ||
        oldWidget.layers != widget.layers) {
      _syncSelectionOverlay(_style!);
    }

    if (oldWidget.userLocation != widget.userLocation) {
      _syncUserLocation(_style!);
    }

    if (oldWidget.searchAnchor != widget.searchAnchor) {
      _syncSearchAnchor(_style!);
    }

    if (oldWidget.nearbyCenter != widget.nearbyCenter ||
        oldWidget.nearbyRadiusMeters != widget.nearbyRadiusMeters) {
      _syncNearbyRadius(_style!);
    }

    if (oldWidget.residentMibaCenter != widget.residentMibaCenter) {
      _syncResidentMiba(_style!);
    }

    if (oldWidget.activeSession != widget.activeSession) {
      _syncParkedCar(_style!);
    }

    if (oldWidget.activeRoute != widget.activeRoute) {
      _syncActiveRoute(_style!);
    }

    if (oldWidget.reports != widget.reports) {
      _syncCommunityReports(_style!);
    }
  }

  MapStyle _currentMapStyle() {
    if (_usingOfflineFallback) {
      return MapStyle.json(
        buildOfflineFallbackStyleJson(darkMode: widget.darkMode),
      );
    }
    return MapStyle.url(widget.darkMode ? styleUrlDark : styleUrlLight);
  }

  Future<void> _handleStyleLoaded(StyleController style) async {
    _style = style;
    _styleReady = false;
    _lastRegimeKey = null;
    _lastLayerVis = const {};

    try {
      await _registerSourcesAndLayers(style);
      if (!mounted || _style != style) return;

      _styleReady = true;
      await style.batch(() {
        _syncRegimeStyle(style);
        _syncLayerVisibility(style, forceAll: true);
        _applySelectionFilter(style);
      });
      await _syncSelectionPoint(style);
      await _syncUserLocation(style);
      await _syncSearchAnchor(style);
      await _syncNearbyRadius(style);
      await _syncResidentMiba(style);
      await _syncParkedCar(style);
      await _syncActiveRoute(style);
      await _syncCommunityReports(style);
    } catch (err) {
      debugPrint('ParkingMapWidget style setup error: $err');
    }
  }

  Future<void> _registerSourcesAndLayers(StyleController style) async {
    if (style.sources[cabaParkingSourceId] == null) {
      await style.sources.add(
        VectorSource.url(
          id: cabaParkingSourceId,
          url: widget.pmtilesSourceUrl.isNotEmpty
              ? widget.pmtilesSourceUrl
              : LocalPmtilesProvider.vectorSourceUrl,
          minZoom: cabaParkingMinZoom,
          maxZoom: cabaParkingMaxZoom,
          bounds: cabaParkingBounds,
          attribution: 'GCBA · OpenStreetMap · Mapillary (CC BY-SA 4.0)',
        ),
      );
    }

    final emptyGeoJson = buildPointFeatureCollection(null);
    for (final srcId in const [
      communityReportsSourceId,
      selectedPointSourceId,
      parkedCarSourceId,
      userGpsSourceId,
      searchAnchorSourceId,
      nearbyRadiusSourceId,
      residentMibaSourceId,
      activeRouteSourceId,
    ]) {
      if (style.sources[srcId] == null) {
        await style.sources.add(
          GeoJsonSource.data(id: srcId, data: emptyGeoJson),
        );
      }
    }

    final specs = buildParkingLayerJsonSpecs(
      includeTextLabels: !_usingOfflineFallback,
      darkMode: widget.darkMode,
    );
    for (final spec in specs) {
      final id = spec['id'] as String;
      if (style.layers[id] == null) {
        await style.layers.add(StyleLayer.fromJson(spec));
      }
    }
  }

  void _syncRegimeStyle(StyleController style) {
    applyRegimeStyleUpdates(
      style: style,
      regime: widget.regimeSnapshot,
      layers: widget.layers,
      colorblindFriendly: widget.colorblindFriendly,
    );
    _lastRegimeKey = widget.regimeSnapshot.styleKey(
      onlyMapillaryAlerts: widget.layers.onlyMapillaryAlerts,
      colorblindFriendly: widget.colorblindFriendly,
    );
  }

  void _syncLayerVisibility(StyleController style, {required bool forceAll}) {
    final visMap = buildLayerVisibilityMap(widget.layers);
    final updated = Map<String, bool>.from(_lastLayerVis);
    for (final entry in visMap.entries) {
      if (!forceAll && _lastLayerVis[entry.key] == entry.value) continue;
      final layer = style.layers[entry.key];
      if (layer != null) {
        layer.visible = entry.value;
        updated[entry.key] = entry.value;
      }
    }
    _lastLayerVis = updated;
  }

  void _applySelectionFilter(StyleController style) {
    applySelectionHighlight(
      style: style,
      selected: widget.selectedFeature,
      enabled: widget.highlightSelectedElement,
      layers: widget.layers,
    );
  }

  Future<void> _syncSelectionPoint(StyleController style) async {
    if (style.sources[selectedPointSourceId] == null) return;
    await style.sources.updateGeoJsonData(
      selectedPointSourceId,
      buildSelectedFeatureCollection(
        widget.selectedFeature,
        enabled: widget.highlightSelectedElement,
        layers: widget.layers,
      ),
    );
  }

  Future<void> _syncSelectionOverlay(StyleController style) async {
    await style.batch(() => _applySelectionFilter(style));
    await _syncSelectionPoint(style);
  }

  Future<void> _syncUserLocation(StyleController style) async {
    if (style.sources[userGpsSourceId] == null) return;
    await style.sources.updateGeoJsonData(
      userGpsSourceId,
      buildPointFeatureCollection(widget.userLocation),
    );
  }

  Future<void> _syncSearchAnchor(StyleController style) async {
    if (style.sources[searchAnchorSourceId] == null) return;
    await style.sources.updateGeoJsonData(
      searchAnchorSourceId,
      buildPointFeatureCollection(widget.searchAnchor),
    );
  }

  Future<void> _syncNearbyRadius(StyleController style) async {
    if (style.sources[nearbyRadiusSourceId] == null) return;
    await style.sources.updateGeoJsonData(
      nearbyRadiusSourceId,
      buildNearbyRadiusFeatureCollection(
        widget.nearbyCenter,
        widget.nearbyRadiusMeters,
      ),
    );
  }

  Future<void> _syncResidentMiba(StyleController style) async {
    if (style.sources[residentMibaSourceId] == null) return;
    await style.sources.updateGeoJsonData(
      residentMibaSourceId,
      buildNearbyRadiusFeatureCollection(
        widget.residentMibaCenter,
        widget.residentMibaCenter != null ? 300 : null,
      ),
    );
  }

  Future<void> _syncParkedCar(StyleController style) async {
    if (style.sources[parkedCarSourceId] == null) return;
    final sess = widget.activeSession;
    await style.sources.updateGeoJsonData(
      parkedCarSourceId,
      buildPointFeatureCollection(
        sess == null ? null : LngLat(sess.lng, sess.lat),
      ),
    );
  }

  Future<void> _syncActiveRoute(StyleController style) async {
    if (style.sources[activeRouteSourceId] == null) return;
    await style.sources.updateGeoJsonData(
      activeRouteSourceId,
      buildRouteFeatureCollection(widget.activeRoute),
    );
  }

  Future<void> _syncCommunityReports(StyleController style) async {
    if (style.sources[communityReportsSourceId] == null) return;
    await style.sources.updateGeoJsonData(
      communityReportsSourceId,
      GeoJsonData.json({
        'type': 'FeatureCollection',
        'features': [
          for (final r in widget.reports)
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [r.lng, r.lat],
              },
              'properties': {
                'id': r.id,
                'category': r.category.value,
                'street': r.street,
                'altura': r.altura,
              },
            },
        ],
      }),
    );
  }

  Future<void> _handleMapClick(MapEventClick event) async {
    final controller = _controller;
    final style = _style;
    if (controller == null || style == null || !_styleReady) return;

    final tapLngLat = LngLat(event.point.lon, event.point.lat);

    if (widget.reportPickMode && widget.onPickReportLocation != null) {
      VeredaProps? prefill;
      final veredaLayers = [
        for (final lid in const ['veredas-solid', 'veredas-dashed'])
          if (style.layers[lid] != null && style.layers[lid]!.visible) lid,
      ];
      if (veredaLayers.isNotEmpty) {
        final pickRect = Rect.fromCenter(
          center: event.screenPoint,
          width: 24,
          height: 24,
        );
        final vHits = await controller.queryRenderedFeatures(
          QueryGeometry.rect(pickRect),
          layerIds: veredaLayers,
        );
        if (!mounted) return;
        for (final hit in vHits) {
          final props = hit.properties;
          if (props.isNotEmpty) {
            prefill = VeredaProps.fromMap(
              props.map((k, v) => MapEntry(k, v)),
            );
            break;
          }
        }
      }
      widget.onPickReportLocation!(tapLngLat, prefill);
      return;
    }

    final availableInteractive = [
      for (final lid in interactiveLayerIds)
        if (style.layers[lid] != null && style.layers[lid]!.visible) lid,
    ];
    if (availableInteractive.isEmpty) {
      widget.onSelectFeatures?.call(const []);
      widget.onSelectFeature(null);
      return;
    }

    final zoom = controller.camera?.zoom ?? 15.0;
    final boxSize = zoom >= 17.0 ? 16.0 : 22.0;
    final tapRect = Rect.fromCenter(
      center: event.screenPoint,
      width: boxSize,
      height: boxSize,
    );
    final pointLineLayers = [
      for (final lid in availableInteractive)
        if (!polygonInteractiveLayerIds.contains(lid)) lid,
    ];
    final polygonLayers = [
      for (final lid in availableInteractive)
        if (polygonInteractiveLayerIds.contains(lid)) lid,
    ];
    final ptLineHits = pointLineLayers.isEmpty
        ? const <RenderedFeature>[]
        : await controller.queryRenderedFeatures(
            QueryGeometry.rect(tapRect),
            layerIds: pointLineLayers,
          );
    if (!mounted) return;
    final polyHits = polygonLayers.isEmpty
        ? const <RenderedFeature>[]
        : await controller.queryRenderedFeatures(
            QueryGeometry.point(event.screenPoint),
            layerIds: polygonLayers,
          );
    if (!mounted) return;
    final hits = <RenderedFeature>[...ptLineHits, ...polyHits];

    if (hits.isEmpty) {
      widget.onSelectFeatures?.call(const []);
      widget.onSelectFeature(null);
      return;
    }

    final hasVeredaHit = hits.any(
      (h) => h.layerId == 'veredas-solid' || h.layerId == 'veredas-dashed',
    );

    var contextHits = const <RenderedFeature>[];
    if (hasVeredaHit) {
      final availableContext = [
        for (final lid in contextCheckLayerIds)
          if (style.layers[lid] != null && style.layers[lid]!.visible) lid,
      ];
      if (availableContext.isNotEmpty) {
        final ctxRect = Rect.fromCenter(
          center: event.screenPoint,
          width: 48,
          height: 48,
        );
        contextHits = await controller.queryRenderedFeatures(
          QueryGeometry.rect(ctxRect),
          layerIds: availableContext,
        );
        if (!mounted) return;
      }
    }

    final resolvedAll = resolveAllSelectedFeatures(
      tapLngLat: tapLngLat,
      hits: hits,
      contextHits: contextHits,
      reports: widget.reports,
    );

    widget.onSelectFeatures?.call(resolvedAll);
    widget.onSelectFeature(resolvedAll.isEmpty ? null : resolvedAll.first);
  }

  void _handleCameraMoveEnd(MapEventCameraMoveEnd event) {
    final cb = widget.onViewportChanged;
    if (cb == null) return;
    _moveDebounce?.cancel();
    _moveDebounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      cb(
        MapViewport(
          lng: event.camera.center.lon,
          lat: event.camera.center.lat,
          zoom: event.camera.zoom,
        ),
      );
    });
  }

  void _handleMapError(MapEventError event) {
    debugPrint('MapLibre error (${event.kind}): ${event.message}');
    if (event.kind == MapErrorKind.style && !_usingOfflineFallback && mounted) {
      setState(() {
        _usingOfflineFallback = true;
        _styleReady = false;
      });
      widget.onOfflineFallbackChanged?.call(true);
    }
  }

  void _handleMapLongClick(MapEventLongClick event) {
    final tapLngLat = LngLat(event.point.lon, event.point.lat);
    if (widget.reportPickMode && widget.onPickReportLocation != null) {
      widget.onPickReportLocation!(tapLngLat, null);
      return;
    }
    final pointFeat = SelectedPoint(tapLngLat);
    widget.onSelectFeatures?.call([pointFeat]);
    widget.onSelectFeature(pointFeat);
  }

  @override
  Widget build(BuildContext context) {
    return MapLibreMap(
      options: MapOptions(
        style: _currentMapStyle(),
        initCamera: _initialCamera,
        minZoom: 10.5,
        maxZoom: 19,
        minPitch: 0,
        maxPitch: const PitchLimit.fixed(0),
        maxBounds: cabaMaxBounds,
        padding: widget.mapPadding,
        paddingKeep: PaddingKeep.picture,
        movements: MapMovements(
          rotate: widget.mapOrientation == MapOrientation.headingUp,
          pitch: false,
        ),
        loadColor: widget.darkMode
            ? const Color(0xFF0F172A)
            : const Color(0xFFF1F5F9),
      ),
      onMapCreated: (controller) {
        _controller = controller;
        widget.onMapReady?.call(
          ParkingMapHandle(
            (lng, lat, {double zoom = 16.0}) async {
              final update = CameraUpdate.position(
                center: Geographic(lon: lng, lat: lat),
                zoom: zoom,
              );
              if (widget.reducedMotion) {
                await controller.moveCamera(update);
              } else {
                await controller.animateCamera(
                  update,
                  animation: const CameraAnimation.ease(
                    duration: Duration(milliseconds: 650),
                  ),
                );
              }
            },
            () async {
              final cam = controller.camera;
              if (cam == null) return;
              final update = CameraUpdate.position(
                center: cam.center,
                zoom: cam.zoom,
                bearing: 0,
              );
              if (widget.reducedMotion) {
                await controller.moveCamera(update);
              } else {
                await controller.animateCamera(
                  update,
                  animation: const CameraAnimation.ease(
                    duration: Duration(milliseconds: 350),
                  ),
                );
              }
            },
            (west, south, east, north) async {
              final update = CameraUpdate.bounds(
                GeoBox(
                  west: west,
                  south: south,
                  east: east,
                  north: north,
                ),
                margin: const EdgeInsets.all(32),
                maxZoom: 17.5,
              );
              if (widget.reducedMotion) {
                await controller.moveCamera(update);
              } else {
                await controller.animateCamera(
                  update,
                  animation: const CameraAnimation.ease(
                    duration: Duration(milliseconds: 650),
                  ),
                );
              }
            },
          ),
        );
      },
      onStyleLoaded: _handleStyleLoaded,
      onClick: _handleMapClick,
      onLongClick: _handleMapLongClick,
      onCameraMoveEnd: _handleCameraMoveEnd,
      onError: _handleMapError,
    );
  }
}
