/// Domain models for Baquía Estacionar (GPS_Parking), ported with full parity
/// from `src/types/parking.ts`.
library;

enum RuleCode {
  permitted24h(0, 'Permitido 24 h (Gratis)'),
  avenueProhibited7to21(1, 'Avenida · Prohibido hábiles 7–21 h'),
  prohibited24h(2, 'Prohibido 24 h'),
  exceptionProhibited7to21(3, 'Prohibido hábiles 7–21 h (excepción)'),
  permitted24hAngle(4, 'Permitido 24 h (45°/90°/paralelo ciclovía)'),
  meteredSimple(5, 'Medido · Tarifa Simple (Blinkay)'),
  meteredProgressive(6, 'Medido · Tarifa Progresiva (Blinkay)');

  const RuleCode(this.code, this.label);

  final int code;
  final String label;

  static RuleCode fromCode(int code) {
    for (final value in RuleCode.values) {
      if (value.code == code) return value;
    }
    throw ArgumentError.value(code, 'code', 'Invalid RuleCode (expected 0..6)');
  }

  static RuleCode? tryFromDynamic(Object? raw) {
    if (raw is RuleCode) return raw;
    if (raw is int && raw >= 0 && raw <= 6) return fromCode(raw);
    if (raw is num) {
      final intVal = raw.toInt();
      if (intVal >= 0 && intVal <= 6) return fromCode(intVal);
    }
    if (raw is String) {
      final parsed = int.tryParse(raw);
      if (parsed != null && parsed >= 0 && parsed <= 6) return fromCode(parsed);
    }
    return null;
  }
}

class LngLat {
  const LngLat(this.lng, this.lat);

  final double lng;
  final double lat;

  List<double> toJson() => [lng, lat];

  static LngLat fromList(List<dynamic> coords) {
    if (coords.length < 2) {
      throw ArgumentError('Expected [lng, lat] coordinate pair');
    }
    return LngLat((coords[0] as num).toDouble(), (coords[1] as num).toDouble());
  }

  @override
  bool operator ==(Object other) =>
      other is LngLat && other.lng == lng && other.lat == lat;

  @override
  int get hashCode => Object.hash(lng, lat);

  @override
  String toString() => 'LngLat($lng, $lat)';
}

class HolidayItem {
  const HolidayItem({
    required this.fecha,
    required this.nombre,
    required this.tipo,
  });

  /// ISO date string `YYYY-MM-DD`.
  final String fecha;
  final String nombre;
  final String tipo;

  factory HolidayItem.fromJson(Map<String, dynamic> json) {
    return HolidayItem(
      fecha: (json['fecha'] ?? '').toString(),
      nombre: (json['nombre'] ?? '').toString(),
      tipo: (json['tipo'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'fecha': fecha,
        'nombre': nombre,
        'tipo': tipo,
      };
}

class BarrioIndexItem {
  const BarrioIndexItem({
    required this.name,
    required this.comuna,
    required this.center,
    required this.veredas,
    required this.medido,
  });

  final String name;
  final int comuna;
  final LngLat center;
  final int veredas;
  final int medido;

  factory BarrioIndexItem.fromJson(Map<String, dynamic> json) {
    return BarrioIndexItem(
      name: (json['name'] ?? '').toString(),
      comuna: (json['comuna'] as num?)?.toInt() ?? 0,
      center: LngLat.fromList(json['center'] as List<dynamic>),
      veredas: (json['veredas'] as num?)?.toInt() ?? 0,
      medido: (json['medido'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'comuna': comuna,
        'center': center.toJson(),
        'veredas': veredas,
        'medido': medido,
      };
}

enum LayerChipKey {
  veredas('veredas', 'Veredas'),
  busZones('busZones', 'Paradas ±10m'),
  garages('garages', 'Garajes (P)'),
  cajones('cajones', 'Cajones/Taxis'),
  entornos('entornos', 'Entornos'),
  zonasRestringidas('zonasRestringidas', 'Centro/Peat.'),
  extrasUrbanos('extrasUrbanos', 'Ferias/Decks'),
  mapillary('mapillary', 'Carteles calle'),
  ciclovias('ciclovias', 'Ciclovías'),
  metrobus('metrobus', 'Metrobus'),
  community('community', 'Comunidad'),
  onlyMapillaryAlerts('onlyMapillaryAlerts', '⚠ Solo alertas'),
  delitoAutomotor('delitoAutomotor', 'Delito auto'),
  riesgoHidrico('riesgoHidrico', 'Inundable'),
  cortesTransito('cortesTransito', 'Cortes/Obras'),
  contenedores('contenedores', 'Contenedores'),
  playasPublicas('playasPublicas', 'Playas púb.'),
  camarasControl('camarasControl', 'Cámaras'),
  cargadoresEv('cargadoresEv', 'Cargadores EV'),
  arboladoRiesgo('arboladoRiesgo', 'Arbolado'),
  estadiosAcarreo('estadiosAcarreo', 'Estadios/Grúa'),
  ochavas('ochavas', 'Ochavas 5m'),
  driveways('driveways', 'Portones/Garajes'),
  reservas5m('reservas5m', 'Reservas 5m');

  const LayerChipKey(this.key, this.label);

  final String key;
  final String label;

  static LayerChipKey? tryFromKey(String raw) {
    for (final value in LayerChipKey.values) {
      if (value.key == raw) return value;
    }
    return null;
  }
}

class LayerVisibility {
  const LayerVisibility({
    this.veredas = true,
    this.busZones = true,
    this.garages = false,
    this.cajones = true,
    this.entornos = true,
    this.zonasRestringidas = true,
    this.extrasUrbanos = true,
    this.mapillary = false,
    this.ciclovias = true,
    this.metrobus = true,
    this.community = true,
    this.onlyMapillaryAlerts = false,
    this.delitoAutomotor = false,
    this.riesgoHidrico = false,
    this.cortesTransito = false,
    this.contenedores = false,
    this.playasPublicas = false,
    this.camarasControl = false,
    this.cargadoresEv = false,
    this.arboladoRiesgo = false,
    this.estadiosAcarreo = false,
    this.ochavas = false,
    this.driveways = false,
    this.reservas5m = false,
  });

  final bool veredas;
  final bool busZones;
  final bool garages;
  final bool cajones;
  final bool entornos;
  final bool zonasRestringidas;
  final bool extrasUrbanos;
  final bool mapillary;
  final bool ciclovias;
  final bool metrobus;
  final bool community;
  final bool onlyMapillaryAlerts;
  final bool delitoAutomotor;
  final bool riesgoHidrico;
  final bool cortesTransito;
  final bool contenedores;
  final bool playasPublicas;
  final bool camarasControl;
  final bool cargadoresEv;
  final bool arboladoRiesgo;
  final bool estadiosAcarreo;
  final bool ochavas;
  final bool driveways;
  final bool reservas5m;

  bool isVisible(LayerChipKey chip) {
    switch (chip) {
      case LayerChipKey.veredas:
        return veredas;
      case LayerChipKey.busZones:
        return busZones;
      case LayerChipKey.garages:
        return garages;
      case LayerChipKey.cajones:
        return cajones;
      case LayerChipKey.entornos:
        return entornos;
      case LayerChipKey.zonasRestringidas:
        return zonasRestringidas;
      case LayerChipKey.extrasUrbanos:
        return extrasUrbanos;
      case LayerChipKey.mapillary:
        return mapillary;
      case LayerChipKey.ciclovias:
        return ciclovias;
      case LayerChipKey.metrobus:
        return metrobus;
      case LayerChipKey.community:
        return community;
      case LayerChipKey.onlyMapillaryAlerts:
        return onlyMapillaryAlerts;
      case LayerChipKey.delitoAutomotor:
        return delitoAutomotor;
      case LayerChipKey.riesgoHidrico:
        return riesgoHidrico;
      case LayerChipKey.cortesTransito:
        return cortesTransito;
      case LayerChipKey.contenedores:
        return contenedores;
      case LayerChipKey.playasPublicas:
        return playasPublicas;
      case LayerChipKey.camarasControl:
        return camarasControl;
      case LayerChipKey.cargadoresEv:
        return cargadoresEv;
      case LayerChipKey.arboladoRiesgo:
        return arboladoRiesgo;
      case LayerChipKey.estadiosAcarreo:
        return estadiosAcarreo;
      case LayerChipKey.ochavas:
        return ochavas;
      case LayerChipKey.driveways:
        return driveways;
      case LayerChipKey.reservas5m:
        return reservas5m;
    }
  }

  LayerVisibility toggle(LayerChipKey chip) {
    return set(chip, !isVisible(chip));
  }

  LayerVisibility set(LayerChipKey chip, bool value) {
    switch (chip) {
      case LayerChipKey.veredas:
        return copyWith(veredas: value);
      case LayerChipKey.busZones:
        return copyWith(busZones: value);
      case LayerChipKey.garages:
        return copyWith(garages: value);
      case LayerChipKey.cajones:
        return copyWith(cajones: value);
      case LayerChipKey.entornos:
        return copyWith(entornos: value);
      case LayerChipKey.zonasRestringidas:
        return copyWith(zonasRestringidas: value);
      case LayerChipKey.extrasUrbanos:
        return copyWith(extrasUrbanos: value);
      case LayerChipKey.mapillary:
        return copyWith(mapillary: value);
      case LayerChipKey.ciclovias:
        return copyWith(ciclovias: value);
      case LayerChipKey.metrobus:
        return copyWith(metrobus: value);
      case LayerChipKey.community:
        return copyWith(community: value);
      case LayerChipKey.onlyMapillaryAlerts:
        return copyWith(onlyMapillaryAlerts: value);
      case LayerChipKey.delitoAutomotor:
        return copyWith(delitoAutomotor: value);
      case LayerChipKey.riesgoHidrico:
        return copyWith(riesgoHidrico: value);
      case LayerChipKey.cortesTransito:
        return copyWith(cortesTransito: value);
      case LayerChipKey.contenedores:
        return copyWith(contenedores: value);
      case LayerChipKey.playasPublicas:
        return copyWith(playasPublicas: value);
      case LayerChipKey.camarasControl:
        return copyWith(camarasControl: value);
      case LayerChipKey.cargadoresEv:
        return copyWith(cargadoresEv: value);
      case LayerChipKey.arboladoRiesgo:
        return copyWith(arboladoRiesgo: value);
      case LayerChipKey.estadiosAcarreo:
        return copyWith(estadiosAcarreo: value);
      case LayerChipKey.ochavas:
        return copyWith(ochavas: value);
      case LayerChipKey.driveways:
        return copyWith(driveways: value);
      case LayerChipKey.reservas5m:
        return copyWith(reservas5m: value);
    }
  }

  LayerVisibility copyWith({
    bool? veredas,
    bool? busZones,
    bool? garages,
    bool? cajones,
    bool? entornos,
    bool? zonasRestringidas,
    bool? extrasUrbanos,
    bool? mapillary,
    bool? ciclovias,
    bool? metrobus,
    bool? community,
    bool? onlyMapillaryAlerts,
    bool? delitoAutomotor,
    bool? riesgoHidrico,
    bool? cortesTransito,
    bool? contenedores,
    bool? playasPublicas,
    bool? camarasControl,
    bool? cargadoresEv,
    bool? arboladoRiesgo,
    bool? estadiosAcarreo,
    bool? ochavas,
    bool? driveways,
    bool? reservas5m,
  }) {
    return LayerVisibility(
      veredas: veredas ?? this.veredas,
      busZones: busZones ?? this.busZones,
      garages: garages ?? this.garages,
      cajones: cajones ?? this.cajones,
      entornos: entornos ?? this.entornos,
      zonasRestringidas: zonasRestringidas ?? this.zonasRestringidas,
      extrasUrbanos: extrasUrbanos ?? this.extrasUrbanos,
      mapillary: mapillary ?? this.mapillary,
      ciclovias: ciclovias ?? this.ciclovias,
      metrobus: metrobus ?? this.metrobus,
      community: community ?? this.community,
      onlyMapillaryAlerts: onlyMapillaryAlerts ?? this.onlyMapillaryAlerts,
      delitoAutomotor: delitoAutomotor ?? this.delitoAutomotor,
      riesgoHidrico: riesgoHidrico ?? this.riesgoHidrico,
      cortesTransito: cortesTransito ?? this.cortesTransito,
      contenedores: contenedores ?? this.contenedores,
      playasPublicas: playasPublicas ?? this.playasPublicas,
      camarasControl: camarasControl ?? this.camarasControl,
      cargadoresEv: cargadoresEv ?? this.cargadoresEv,
      arboladoRiesgo: arboladoRiesgo ?? this.arboladoRiesgo,
      estadiosAcarreo: estadiosAcarreo ?? this.estadiosAcarreo,
      ochavas: ochavas ?? this.ochavas,
      driveways: driveways ?? this.driveways,
      reservas5m: reservas5m ?? this.reservas5m,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LayerVisibility &&
      other.veredas == veredas &&
      other.busZones == busZones &&
      other.garages == garages &&
      other.cajones == cajones &&
      other.entornos == entornos &&
      other.zonasRestringidas == zonasRestringidas &&
      other.extrasUrbanos == extrasUrbanos &&
      other.mapillary == mapillary &&
      other.ciclovias == ciclovias &&
      other.metrobus == metrobus &&
      other.community == community &&
      other.onlyMapillaryAlerts == onlyMapillaryAlerts &&
      other.delitoAutomotor == delitoAutomotor &&
      other.riesgoHidrico == riesgoHidrico &&
      other.cortesTransito == cortesTransito &&
      other.contenedores == contenedores &&
      other.playasPublicas == playasPublicas &&
      other.camarasControl == camarasControl &&
      other.cargadoresEv == cargadoresEv &&
      other.arboladoRiesgo == arboladoRiesgo &&
      other.estadiosAcarreo == estadiosAcarreo &&
      other.ochavas == ochavas &&
      other.driveways == driveways &&
      other.reservas5m == reservas5m;

  @override
  int get hashCode => Object.hashAll([
        veredas,
        busZones,
        garages,
        cajones,
        entornos,
        zonasRestringidas,
        extrasUrbanos,
        mapillary,
        ciclovias,
        metrobus,
        community,
        onlyMapillaryAlerts,
        delitoAutomotor,
        riesgoHidrico,
        cortesTransito,
        contenedores,
        playasPublicas,
        camarasControl,
        cargadoresEv,
        arboladoRiesgo,
        estadiosAcarreo,
        ochavas,
        driveways,
        reservas5m,
      ]);
}

enum TarifaType {
  none(''),
  simple('simple'),
  progresiva('progresiva');

  const TarifaType(this.value);
  final String value;

  static TarifaType fromString(String? raw) {
    if (raw == 'simple') return TarifaType.simple;
    if (raw == 'progresiva') return TarifaType.progresiva;
    return TarifaType.none;
  }
}

class VeredaProps {
  const VeredaProps({
    required this.id,
    required this.calle,
    required this.tipo,
    required this.sent,
    required this.lado,
    required this.alt,
    required this.par,
    required this.barrio,
    required this.com,
    required this.rule,
    required this.tar,
    required this.tzon,
    required this.exc,
    required this.cic,
    required this.cics,
    required this.mb,
    required this.f6594,
    required this.bus,
    required this.caj,
    required this.tax,
    required this.osm,
    required this.conf,
    required this.mnp,
    required this.mcic,
    required this.mcnf,
    this.conv = 0,
  });

  final String id;
  final String calle;
  final String tipo;
  final String sent;

  /// `'I'`, `'D'`, or `''`.
  final String lado;
  final String alt;
  final String par;
  final String barrio;
  final int com;
  final RuleCode rule;
  final TarifaType tar;
  final String tzon;
  final int exc;
  final int cic;
  final int cics;
  final int mb;
  final int f6594;
  final int bus;
  final int caj;
  final int tax;
  final String osm;
  final int conf;
  final int mnp;
  final int mcic;
  final int mcnf;

  /// 0=normal, 1=calle de convivencia (prohib. 24h salvo dársenas),
  /// 2=peatonal, 3=convivencia con dársenas/medido.
  final int conv;

  factory VeredaProps.fromMap(Map<String, dynamic> m) {
    return VeredaProps(
      id: (m['id'] ?? '').toString(),
      calle: (m['calle'] ?? '').toString(),
      tipo: (m['tipo'] ?? '').toString(),
      sent: (m['sent'] ?? '').toString(),
      lado: _parseLado(m['lado']),
      alt: (m['alt'] ?? '').toString(),
      par: (m['par'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      com: _asInt(m['com']),
      rule: RuleCode.tryFromDynamic(m['rule']) ?? RuleCode.permitted24h,
      tar: TarifaType.fromString(m['tar']?.toString()),
      tzon: (m['tzon'] ?? '').toString(),
      exc: _asInt(m['exc']),
      cic: _asInt(m['cic']),
      cics: _asInt(m['cics']),
      mb: _asInt(m['mb']),
      f6594: _asInt(m['f6594']),
      bus: _asInt(m['bus']),
      caj: _asInt(m['caj']),
      tax: _asInt(m['tax']),
      osm: (m['osm'] ?? '').toString(),
      conf: _asInt(m['conf']),
      mnp: _asInt(m['mnp']),
      mcic: _asInt(m['mcic']),
      mcnf: _asInt(m['mcnf']),
      conv: _asInt(m['conv']),
    );
  }
}

class BusZoneProps {
  const BusZoneProps({
    required this.calle,
    required this.altura,
    required this.lado,
    required this.barrio,
    required this.lineas,
    this.longM,
    this.src,
    this.verif,
    this.mlyYr,
    this.osmYr,
  });

  final String calle;
  final String altura;
  final String lado;
  final String barrio;
  final String lineas;
  final double? longM;
  final String? src;

  /// E.g. `mly_osm`, `mly`, `osm`, `osm_mly`, `osm_only`, `gcba_2019`.
  final String? verif;
  final int? mlyYr;
  final int? osmYr;

  factory BusZoneProps.fromMap(Map<String, dynamic> m) {
    return BusZoneProps(
      calle: (m['calle'] ?? '').toString(),
      altura: (m['altura'] ?? '').toString(),
      lado: (m['lado'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      lineas: (m['lineas'] ?? '').toString(),
      longM: _asNullableDouble(m['long_m']),
      src: m['src']?.toString(),
      verif: m['verif']?.toString(),
      mlyYr: _asNullableInt(m['mly_yr']),
      osmYr: _asNullableInt(m['osm_yr']),
    );
  }
}

class GarageProps {
  const GarageProps({
    required this.nombre,
    required this.dir,
    required this.barrio,
    required this.tipo,
    required this.pisos,
    required this.fee,
    required this.horas,
    required this.cap,
    required this.src,
  });

  final String nombre;
  final String dir;
  final String barrio;
  final String tipo;
  final int pisos;
  final String fee;
  final String horas;
  final String cap;
  final String src;

  factory GarageProps.fromMap(Map<String, dynamic> m) {
    return GarageProps(
      nombre: (m['nombre'] ?? '').toString(),
      dir: (m['dir'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      tipo: (m['tipo'] ?? '').toString(),
      pisos: _asInt(m['pisos']),
      fee: (m['fee'] ?? '').toString(),
      horas: (m['horas'] ?? '').toString(),
      cap: (m['cap'] ?? '').toString(),
      src: (m['src'] ?? '').toString(),
    );
  }
}

enum CajonKind {
  cargaDescarga('carga_descarga'),
  paradaTaxi('parada_taxi'),
  cajonMotos('cajon_motos');

  const CajonKind(this.value);
  final String value;

  static CajonKind fromString(String? raw) {
    for (final v in CajonKind.values) {
      if (v.value == raw) return v;
    }
    return CajonKind.cargaDescarga;
  }
}

class CajonProps {
  const CajonProps({
    required this.kind,
    required this.label,
    required this.horario,
    required this.calle,
    required this.barrio,
    required this.src,
  });

  final CajonKind kind;
  final String label;
  final String horario;
  final String calle;
  final String barrio;
  final String src;

  factory CajonProps.fromMap(Map<String, dynamic> m) {
    return CajonProps(
      kind: CajonKind.fromString(m['kind']?.toString()),
      label: (m['label'] ?? '').toString(),
      horario: (m['horario'] ?? '').toString(),
      calle: (m['calle'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      src: (m['src'] ?? '').toString(),
    );
  }
}

enum MapillarySignCategory {
  noParking('no_parking'),
  noParkingTime('no_parking_time'),
  noStopping('no_stopping'),
  cicloviaRemapped('ciclovia_remapped'),
  parkingInfo('parking_info'),
  disabledParking('disabled_parking');

  const MapillarySignCategory(this.value);
  final String value;

  static MapillarySignCategory fromString(String? raw) {
    for (final v in MapillarySignCategory.values) {
      if (v.value == raw) return v;
    }
    return MapillarySignCategory.noParking;
  }
}

class MapillarySignProps {
  const MapillarySignProps({
    required this.id,
    required this.cat,
    required this.ov,
    required this.yr,
    required this.yr0,
    required this.recent,
    required this.dir,
    required this.ang,
    required this.dist,
    required this.calle,
    required this.lado,
    required this.altura,
    required this.barrio,
    required this.nearCic,
    required this.aveCrn,
    required this.status,
    this.tp = 0,
    this.tw = 0,
    this.sh = '',
  });

  final String id;
  final MapillarySignCategory cat;
  final String ov;
  final int yr;
  final int yr0;
  final int recent;
  final double dir;
  final double ang;
  final double dist;
  final String calle;
  final String lado;
  final String altura;
  final String barrio;
  final int nearCic;
  final int aveCrn;
  final String status;
  final int tp;
  final int tw;
  final String sh;

  bool get hasTimePlate => tp == 1 || cat == MapillarySignCategory.noParkingTime;
  bool get hasTowPlate => tw == 1;

  factory MapillarySignProps.fromMap(Map<String, dynamic> m) {
    return MapillarySignProps(
      id: (m['id'] ?? '').toString(),
      cat: MapillarySignCategory.fromString(m['cat']?.toString()),
      ov: (m['ov'] ?? '').toString(),
      yr: _asInt(m['yr']),
      yr0: _asInt(m['yr0']),
      recent: _asInt(m['recent']),
      dir: _asDouble(m['dir']),
      ang: _asDouble(m['ang']),
      dist: _asDouble(m['dist']),
      calle: (m['calle'] ?? '').toString(),
      lado: (m['lado'] ?? '').toString(),
      altura: (m['altura'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      nearCic: _asInt(m['near_cic']),
      aveCrn: _asInt(m['ave_crn']),
      status: (m['status'] ?? '').toString(),
      tp: _asInt(m['tp']),
      tw: _asInt(m['tw']),
      sh: (m['sh'] ?? '').toString(),
    );
  }
}

enum SignReportCategory {
  noParking('no_parking', 'Cartel Prohibido Estacionar'),
  noStopping('no_stopping', 'Prohibido Estacionar y Detenerse'),
  yellowCurb('yellow_curb', 'Cordón amarillo pintado'),
  reserved5m('reserved_5m', 'Reserva 5 m / Discapacidad (sin patente)'),
  busBay('bus_bay', 'Parada de colectivo / cajón pintado'),
  ciclovia('ciclovia', 'Ciclovía / bicisenda nueva'),
  meteredChange('metered_change', 'Cambio en Estacionamiento Medido'),
  garageClosed('garage_closed', 'Garage cerrado / cambio de acceso'),
  allowedChange('allowed_change', 'Ahora permitido estacionar'),
  other('other', 'Otra novedad en la cuadra');

  const SignReportCategory(this.value, this.label);

  final String value;
  final String label;

  static SignReportCategory fromString(String? raw) {
    for (final v in SignReportCategory.values) {
      if (v.value == raw) return v;
    }
    return SignReportCategory.other;
  }
}

enum SignReportSchedule {
  always24h('24h'),
  weekdays7to21('weekdays_7_21'),
  weekdays8to20('weekdays_8_20'),
  weekdays7to19('weekdays_7_19'),
  metered('metered'),
  other('other');

  const SignReportSchedule(this.value);
  final String value;

  static SignReportSchedule fromString(String? raw) {
    for (final v in SignReportSchedule.values) {
      if (v.value == raw) return v;
    }
    return SignReportSchedule.other;
  }
}

class SignReport {
  const SignReport({
    required this.id,
    required this.ownerId,
    required this.authorName,
    required this.isPublic,
    required this.lat,
    required this.lng,
    required this.street,
    required this.altura,
    required this.lado,
    required this.barrio,
    required this.category,
    required this.schedule,
    required this.note,
    required this.createdAtMs,
  });

  final String id;
  final String ownerId;
  final String authorName;
  final bool isPublic;
  final double lat;
  final double lng;
  final String street;
  final String altura;
  final String lado;
  final String barrio;
  final SignReportCategory category;
  final SignReportSchedule schedule;
  final String note;
  final int createdAtMs;

  factory SignReport.fromJson(Map<String, dynamic> json) {
    return SignReport(
      id: (json['id'] ?? '').toString(),
      ownerId: (json['ownerId'] ?? '').toString(),
      authorName: (json['authorName'] ?? '').toString(),
      isPublic: json['isPublic'] == true,
      lat: _asDouble(json['lat']),
      lng: _asDouble(json['lng']),
      street: (json['street'] ?? '').toString(),
      altura: (json['altura'] ?? '').toString(),
      lado: _parseLado(json['lado']),
      barrio: (json['barrio'] ?? '').toString(),
      category: SignReportCategory.fromString(json['category']?.toString()),
      schedule: SignReportSchedule.fromString(json['schedule']?.toString()),
      note: (json['note'] ?? '').toString(),
      createdAtMs: _asInt(json['createdAtMs']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'authorName': authorName,
        'isPublic': isPublic,
        'lat': lat,
        'lng': lng,
        'street': street,
        'altura': altura,
        'lado': lado,
        'barrio': barrio,
        'category': category.value,
        'schedule': schedule.value,
        'note': note,
        'createdAtMs': createdAtMs,
      };
}

enum SignReportVoteKind {
  confirm('confirm'),
  gone('gone');

  const SignReportVoteKind(this.value);
  final String value;

  static SignReportVoteKind fromString(String? raw) {
    return raw == 'gone' ? SignReportVoteKind.gone : SignReportVoteKind.confirm;
  }
}

class SignReportVote {
  const SignReportVote({
    required this.id,
    required this.ownerId,
    required this.reportId,
    required this.vote,
    required this.createdAtMs,
  });

  final String id;
  final String ownerId;
  final String reportId;
  final SignReportVoteKind vote;
  final int createdAtMs;

  factory SignReportVote.fromJson(Map<String, dynamic> json) {
    return SignReportVote(
      id: (json['id'] ?? '').toString(),
      ownerId: (json['ownerId'] ?? '').toString(),
      reportId: (json['reportId'] ?? '').toString(),
      vote: SignReportVoteKind.fromString(json['vote']?.toString()),
      createdAtMs: _asInt(json['createdAtMs']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'reportId': reportId,
        'vote': vote.value,
        'createdAtMs': createdAtMs,
      };
}

enum ParkingAlarmMode {
  auto('auto'),
  ruleChangeOnly('rule_change'),
  customExactTime('custom_time');

  const ParkingAlarmMode(this.value);

  final String value;

  static ParkingAlarmMode fromString(String? raw) {
    switch (raw) {
      case 'rule_change':
        return ParkingAlarmMode.ruleChangeOnly;
      case 'custom_time':
        return ParkingAlarmMode.customExactTime;
      default:
        return ParkingAlarmMode.auto;
    }
  }
}

class ParkingSession {
  const ParkingSession({
    required this.id,
    required this.ownerId,
    required this.lat,
    required this.lng,
    required this.street,
    required this.altura,
    required this.lado,
    required this.barrio,
    required this.rule,
    required this.tarifa,
    required this.blinkayAddress,
    required this.parkedAtMs,
    required this.stayHours,
    required this.reminderEnabled,
    required this.reminderLeadMin,
    required this.nextChangeMs,
    required this.note,
    required this.active,
    this.plannedEndMs,
    this.alarmMode = ParkingAlarmMode.auto,
    this.customAlarmAtMs,
  });

  final String id;
  final String ownerId;
  final double lat;
  final double lng;
  final String street;
  final String altura;
  final String lado;
  final String barrio;
  final RuleCode rule;
  final TarifaType tarifa;
  final String blinkayAddress;
  final int parkedAtMs;
  final double stayHours;
  final bool reminderEnabled;
  final int reminderLeadMin;
  final int nextChangeMs;
  final String note;
  final bool active;

  /// Optional exact planned departure epoch ms (fixed schedule / calendar mode).
  final int? plannedEndMs;

  /// How the reminder trigger is chosen (auto earliest, rule change only, or exact time).
  final ParkingAlarmMode alarmMode;

  /// Optional exact alarm trigger epoch ms when [alarmMode] == [ParkingAlarmMode.customExactTime].
  final int? customAlarmAtMs;

  /// Effective end-of-stay epoch ms, preferring [plannedEndMs] when explicitly set.
  int get effectiveStayEndMs {
    if (plannedEndMs != null && plannedEndMs! > parkedAtMs) {
      return plannedEndMs!;
    }
    return stayHours > 0 ? parkedAtMs + (stayHours * 3600000).round() : 0;
  }

  factory ParkingSession.fromJson(Map<String, dynamic> json) {
    final rawPlannedEnd = json['plannedEndMs'];
    final rawCustomAlarm = json['customAlarmAtMs'];
    return ParkingSession(
      id: (json['id'] ?? '').toString(),
      ownerId: (json['ownerId'] ?? '').toString(),
      lat: _asDouble(json['lat']),
      lng: _asDouble(json['lng']),
      street: (json['street'] ?? '').toString(),
      altura: (json['altura'] ?? '').toString(),
      lado: _parseLado(json['lado']),
      barrio: (json['barrio'] ?? '').toString(),
      rule: RuleCode.tryFromDynamic(json['rule']) ?? RuleCode.permitted24h,
      tarifa: TarifaType.fromString(json['tarifa']?.toString()),
      blinkayAddress: (json['blinkayAddress'] ?? '').toString(),
      parkedAtMs: _asInt(json['parkedAtMs']),
      stayHours: _asDouble(json['stayHours']),
      reminderEnabled: json['reminderEnabled'] == true,
      reminderLeadMin: _asInt(json['reminderLeadMin']),
      nextChangeMs: _asInt(json['nextChangeMs']),
      note: (json['note'] ?? '').toString(),
      active: json['active'] == true,
      plannedEndMs: rawPlannedEnd != null ? _asInt(rawPlannedEnd) : null,
      alarmMode: ParkingAlarmMode.fromString(json['alarmMode']?.toString()),
      customAlarmAtMs:
          rawCustomAlarm != null ? _asInt(rawCustomAlarm) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'lat': lat,
        'lng': lng,
        'street': street,
        'altura': altura,
        'lado': lado,
        'barrio': barrio,
        'rule': rule.code,
        'tarifa': tarifa.value,
        'blinkayAddress': blinkayAddress,
        'parkedAtMs': parkedAtMs,
        'stayHours': stayHours,
        'reminderEnabled': reminderEnabled,
        'reminderLeadMin': reminderLeadMin,
        'nextChangeMs': nextChangeMs,
        'note': note,
        'active': active,
        if (plannedEndMs != null) 'plannedEndMs': plannedEndMs,
        if (alarmMode != ParkingAlarmMode.auto) 'alarmMode': alarmMode.value,
        if (customAlarmAtMs != null) 'customAlarmAtMs': customAlarmAtMs,
      };

  ParkingSession copyWith({
    String? id,
    String? ownerId,
    double? lat,
    double? lng,
    String? street,
    String? altura,
    String? lado,
    String? barrio,
    RuleCode? rule,
    TarifaType? tarifa,
    String? blinkayAddress,
    int? parkedAtMs,
    double? stayHours,
    bool? reminderEnabled,
    int? reminderLeadMin,
    int? nextChangeMs,
    String? note,
    bool? active,
    int? plannedEndMs,
    bool clearPlannedEndMs = false,
    ParkingAlarmMode? alarmMode,
    int? customAlarmAtMs,
    bool clearCustomAlarmAtMs = false,
  }) {
    return ParkingSession(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      street: street ?? this.street,
      altura: altura ?? this.altura,
      lado: lado ?? this.lado,
      barrio: barrio ?? this.barrio,
      rule: rule ?? this.rule,
      tarifa: tarifa ?? this.tarifa,
      blinkayAddress: blinkayAddress ?? this.blinkayAddress,
      parkedAtMs: parkedAtMs ?? this.parkedAtMs,
      stayHours: stayHours ?? this.stayHours,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderLeadMin: reminderLeadMin ?? this.reminderLeadMin,
      nextChangeMs: nextChangeMs ?? this.nextChangeMs,
      note: note ?? this.note,
      active: active ?? this.active,
      plannedEndMs:
          clearPlannedEndMs ? null : (plannedEndMs ?? this.plannedEndMs),
      alarmMode: alarmMode ?? this.alarmMode,
      customAlarmAtMs: clearCustomAlarmAtMs
          ? null
          : (customAlarmAtMs ?? this.customAlarmAtMs),
    );
  }
}

enum EntornoKind {
  escuela('escuela'),
  salud('salud'),
  emergencia('emergencia'),
  pasoNivel('paso_nivel'),
  subte('subte'),
  banco('banco'),
  embajada('embajada');

  const EntornoKind(this.value);
  final String value;

  static EntornoKind fromString(String? raw) {
    for (final v in EntornoKind.values) {
      if (v.value == raw) return v;
    }
    return EntornoKind.escuela;
  }
}

class EntornoProps {
  const EntornoProps({
    required this.kind,
    required this.nombre,
    required this.dir,
    required this.barrio,
    required this.sub,
    required this.sched,
    required this.rad,
    this.mly,
    this.src,
  });

  final EntornoKind kind;
  final String nombre;
  final String dir;
  final String barrio;
  final String sub;
  final String sched;
  final double rad;
  final int? mly;
  final String? src;

  factory EntornoProps.fromMap(Map<String, dynamic> m) {
    return EntornoProps(
      kind: EntornoKind.fromString(m['kind']?.toString()),
      nombre: (m['nombre'] ?? '').toString(),
      dir: (m['dir'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      sub: (m['sub'] ?? '').toString(),
      sched: (m['sched'] ?? '').toString(),
      rad: _asDouble(m['rad']),
      mly: _asNullableInt(m['mly']),
      src: m['src']?.toString(),
    );
  }
}

class ZonaRestringidaProps {
  const ZonaRestringidaProps({
    required this.kind,
    required this.nombre,
    required this.horario,
    required this.ley,
    required this.sched,
  });

  final String kind;
  final String nombre;
  final String horario;
  final String ley;
  final String sched;

  factory ZonaRestringidaProps.fromMap(Map<String, dynamic> m) {
    return ZonaRestringidaProps(
      kind: (m['kind'] ?? 'area_ambiental').toString(),
      nombre: (m['nombre'] ?? '').toString(),
      horario: (m['horario'] ?? '').toString(),
      ley: (m['ley'] ?? '').toString(),
      sched: (m['sched'] ?? '').toString(),
    );
  }
}

enum ViaRestringidaKind {
  convivencia('convivencia'),
  carrilExclusivo('carril_exclusivo'),
  puenteTunel('puente_tunel');

  const ViaRestringidaKind(this.value);
  final String value;

  static ViaRestringidaKind fromString(String? raw) {
    for (final v in ViaRestringidaKind.values) {
      if (v.value == raw) return v;
    }
    return ViaRestringidaKind.convivencia;
  }
}

class ViaRestringidaProps {
  const ViaRestringidaProps({
    required this.kind,
    required this.nombre,
    required this.horario,
    required this.ley,
    required this.sched,
  });

  final ViaRestringidaKind kind;
  final String nombre;
  final String horario;
  final String ley;
  final String sched;

  factory ViaRestringidaProps.fromMap(Map<String, dynamic> m) {
    return ViaRestringidaProps(
      kind: ViaRestringidaKind.fromString(m['kind']?.toString()),
      nombre: (m['nombre'] ?? '').toString(),
      horario: (m['horario'] ?? '').toString(),
      ley: (m['ley'] ?? '').toString(),
      sched: (m['sched'] ?? '').toString(),
    );
  }
}

enum ExtraUrbanoKind {
  feria('feria'),
  deck('deck'),
  ecobici('ecobici');

  const ExtraUrbanoKind(this.value);
  final String value;

  static ExtraUrbanoKind fromString(String? raw) {
    for (final v in ExtraUrbanoKind.values) {
      if (v.value == raw) return v;
    }
    return ExtraUrbanoKind.feria;
  }
}

class ExtraUrbanoProps {
  const ExtraUrbanoProps({
    required this.kind,
    required this.nombre,
    required this.dir,
    required this.barrio,
    required this.horario,
    this.dia,
    this.dow,
    this.h0,
    this.h1,
    this.cap,
    this.src,
  });

  final ExtraUrbanoKind kind;
  final String nombre;
  final String dir;
  final String barrio;
  final String? dia;
  final int? dow;
  final int? h0;
  final int? h1;
  final String horario;
  final String? cap;
  final String? src;

  factory ExtraUrbanoProps.fromMap(Map<String, dynamic> m) {
    return ExtraUrbanoProps(
      kind: ExtraUrbanoKind.fromString(m['kind']?.toString()),
      nombre: (m['nombre'] ?? '').toString(),
      dir: (m['dir'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      dia: m['dia']?.toString(),
      dow: _asNullableInt(m['dow']),
      h0: _asNullableInt(m['h0']),
      h1: _asNullableInt(m['h1']),
      horario: (m['horario'] ?? '').toString(),
      cap: m['cap']?.toString(),
      src: m['src']?.toString(),
    );
  }
}

sealed class SelectedFeature {
  const SelectedFeature(this.lngLat, {this.geometry});
  final LngLat lngLat;
  final Map<String, Object?>? geometry;
}

final class SelectedVereda extends SelectedFeature {
  const SelectedVereda(
    super.lngLat,
    this.props, {
    this.contextAlerts = const [],
    super.geometry,
  });
  final VeredaProps props;
  final List<String> contextAlerts;
}

final class SelectedBusZone extends SelectedFeature {
  const SelectedBusZone(super.lngLat, this.props, {super.geometry});
  final BusZoneProps props;
}

final class SelectedGarage extends SelectedFeature {
  const SelectedGarage(super.lngLat, this.props, {super.geometry});
  final GarageProps props;
}

final class SelectedCajon extends SelectedFeature {
  const SelectedCajon(super.lngLat, this.props, {super.geometry});
  final CajonProps props;
}

final class SelectedEntorno extends SelectedFeature {
  const SelectedEntorno(super.lngLat, this.props, {super.geometry});
  final EntornoProps props;
}

final class SelectedZonaRestringida extends SelectedFeature {
  const SelectedZonaRestringida(super.lngLat, this.props, {super.geometry});
  final ZonaRestringidaProps props;
}

final class SelectedViaRestringida extends SelectedFeature {
  const SelectedViaRestringida(super.lngLat, this.props, {super.geometry});
  final ViaRestringidaProps props;
}

final class SelectedExtraUrbano extends SelectedFeature {
  const SelectedExtraUrbano(super.lngLat, this.props, {super.geometry});
  final ExtraUrbanoProps props;
}

final class SelectedMapillarySign extends SelectedFeature {
  const SelectedMapillarySign(super.lngLat, this.props, {super.geometry});
  final MapillarySignProps props;
}

final class SelectedReport extends SelectedFeature {
  const SelectedReport(super.lngLat, this.report, {super.geometry});
  final SignReport report;
}

class DelitoAutomotorProps {
  const DelitoAutomotorProps({
    required this.id,
    required this.tot,
    required this.dia,
    required this.noc,
    required this.robo,
    required this.hurto,
    required this.niv,
    required this.nivD,
    required this.nivN,
    required this.barrio,
    this.per = '2024–2025',
  });

  final String id;
  final int tot;
  final int dia;
  final int noc;
  final int robo;
  final int hurto;
  final int niv;
  final int nivD;
  final int nivN;
  final String barrio;
  final String per;

  factory DelitoAutomotorProps.fromMap(Map<String, dynamic> m) {
    return DelitoAutomotorProps(
      id: (m['id'] ?? '').toString(),
      tot: _asInt(m['tot']),
      dia: _asInt(m['dia']),
      noc: _asInt(m['noc']),
      robo: _asInt(m['robo']),
      hurto: _asInt(m['hurto']),
      niv: _asInt(m['niv']),
      nivD: _asInt(m['niv_d']),
      nivN: _asInt(m['niv_n']),
      barrio: (m['barrio'] ?? '').toString(),
      per: (m['per'] ?? '2024–2025').toString(),
    );
  }
}

class RiesgoHidricoProps {
  const RiesgoHidricoProps({
    required this.id,
    required this.kind,
    required this.nombre,
    required this.detalle,
    this.comuna = '',
    this.supM2 = 0,
    this.src,
  });

  final String id;
  final String kind;
  final String nombre;
  final String detalle;
  final String comuna;
  final int supM2;
  final String? src;

  factory RiesgoHidricoProps.fromMap(Map<String, dynamic> m) {
    return RiesgoHidricoProps(
      id: (m['id'] ?? '').toString(),
      kind: (m['kind'] ?? 'cuenca_hidrica').toString(),
      nombre: (m['nombre'] ?? '').toString(),
      detalle: (m['detalle'] ?? '').toString(),
      comuna: (m['comuna'] ?? '').toString(),
      supM2: _asInt(m['sup_m2']),
      src: m['src']?.toString(),
    );
  }
}

class CorteObraProps {
  const CorteObraProps({
    required this.id,
    required this.kind,
    required this.nombre,
    required this.detalle,
    required this.horario,
    this.src,
  });

  final String id;
  final String kind;
  final String nombre;
  final String detalle;
  final String horario;
  final String? src;

  factory CorteObraProps.fromMap(Map<String, dynamic> m) {
    return CorteObraProps(
      id: (m['id'] ?? '').toString(),
      kind: (m['kind'] ?? 'obra_vial').toString(),
      nombre: (m['nombre'] ?? '').toString(),
      detalle: (m['detalle'] ?? '').toString(),
      horario: (m['horario'] ?? '').toString(),
      src: m['src']?.toString(),
    );
  }
}

class ContenedorProps {
  const ContenedorProps({
    required this.kind,
    required this.dir,
    required this.barrio,
    required this.eq,
  });

  final String kind;
  final String dir;
  final String barrio;
  final String eq;

  factory ContenedorProps.fromMap(Map<String, dynamic> m) {
    return ContenedorProps(
      kind: (m['kind'] ?? 'humedo').toString(),
      dir: (m['dir'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      eq: (m['eq'] ?? '').toString(),
    );
  }
}

class PlayaPublicaProps {
  const PlayaPublicaProps({
    required this.nombre,
    required this.tipo,
    required this.dir,
    required this.barrio,
    this.src,
  });

  final String nombre;
  final String tipo;
  final String dir;
  final String barrio;
  final String? src;

  factory PlayaPublicaProps.fromMap(Map<String, dynamic> m) {
    return PlayaPublicaProps(
      nombre: (m['nombre'] ?? '').toString(),
      tipo: (m['tipo'] ?? '').toString(),
      dir: (m['dir'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      src: m['src']?.toString(),
    );
  }
}

class CamaraControlProps {
  const CamaraControlProps({
    required this.id,
    required this.tipo,
    required this.dir,
    this.src,
  });

  final String id;
  final String tipo;
  final String dir;
  final String? src;

  factory CamaraControlProps.fromMap(Map<String, dynamic> m) {
    return CamaraControlProps(
      id: (m['id'] ?? '').toString(),
      tipo: (m['tipo'] ?? '').toString(),
      dir: (m['dir'] ?? '').toString(),
      src: m['src']?.toString(),
    );
  }
}

class CargadorEvProps {
  const CargadorEvProps({
    required this.nombre,
    required this.op,
    required this.conn,
    required this.dir,
    required this.barrio,
    required this.acceso,
    required this.horas,
    required this.cap,
    this.src,
  });

  final String nombre;
  final String op;
  final String conn;
  final String dir;
  final String barrio;
  final String acceso;
  final String horas;
  final String cap;
  final String? src;

  factory CargadorEvProps.fromMap(Map<String, dynamic> m) {
    return CargadorEvProps(
      nombre: (m['nombre'] ?? '').toString(),
      op: (m['op'] ?? '').toString(),
      conn: (m['conn'] ?? '').toString(),
      dir: (m['dir'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      acceso: (m['acceso'] ?? '').toString(),
      horas: (m['horas'] ?? '').toString(),
      cap: (m['cap'] ?? '').toString(),
      src: m['src']?.toString(),
    );
  }
}

class ArboladoRiesgoProps {
  const ArboladoRiesgoProps({
    required this.id,
    required this.cnt,
    required this.maxH,
    required this.esp,
    required this.niv,
    this.com = '',
  });

  final String id;
  final int cnt;
  final int maxH;
  final String esp;
  final int niv;
  final String com;

  factory ArboladoRiesgoProps.fromMap(Map<String, dynamic> m) {
    return ArboladoRiesgoProps(
      id: (m['id'] ?? '').toString(),
      cnt: _asInt(m['cnt']),
      maxH: _asInt(m['max_h']),
      esp: (m['esp'] ?? '').toString(),
      niv: _asInt(m['niv']),
      com: (m['com'] ?? '').toString(),
    );
  }
}

class EstadioAcarreoProps {
  const EstadioAcarreoProps({
    required this.kind,
    required this.nombre,
    required this.dir,
    required this.barrio,
    required this.horario,
    this.src,
  });

  final String kind;
  final String nombre;
  final String dir;
  final String barrio;
  final String horario;
  final String? src;

  factory EstadioAcarreoProps.fromMap(Map<String, dynamic> m) {
    return EstadioAcarreoProps(
      kind: (m['kind'] ?? 'estadio').toString(),
      nombre: (m['nombre'] ?? '').toString(),
      dir: (m['dir'] ?? '').toString(),
      barrio: (m['barrio'] ?? '').toString(),
      horario: (m['horario'] ?? '').toString(),
      src: m['src']?.toString(),
    );
  }
}

final class SelectedDelitoAutomotor extends SelectedFeature {
  const SelectedDelitoAutomotor(super.lngLat, this.props, {super.geometry});
  final DelitoAutomotorProps props;
}

final class SelectedRiesgoHidrico extends SelectedFeature {
  const SelectedRiesgoHidrico(super.lngLat, this.props, {super.geometry});
  final RiesgoHidricoProps props;
}

final class SelectedCorteObra extends SelectedFeature {
  const SelectedCorteObra(super.lngLat, this.props, {super.geometry});
  final CorteObraProps props;
}

final class SelectedContenedor extends SelectedFeature {
  const SelectedContenedor(super.lngLat, this.props, {super.geometry});
  final ContenedorProps props;
}

final class SelectedPlayaPublica extends SelectedFeature {
  const SelectedPlayaPublica(super.lngLat, this.props, {super.geometry});
  final PlayaPublicaProps props;
}

final class SelectedCamaraControl extends SelectedFeature {
  const SelectedCamaraControl(super.lngLat, this.props, {super.geometry});
  final CamaraControlProps props;
}

final class SelectedCargadorEv extends SelectedFeature {
  const SelectedCargadorEv(super.lngLat, this.props, {super.geometry});
  final CargadorEvProps props;
}

final class SelectedArboladoRiesgo extends SelectedFeature {
  const SelectedArboladoRiesgo(super.lngLat, this.props, {super.geometry});
  final ArboladoRiesgoProps props;
}

final class SelectedEstadioAcarreo extends SelectedFeature {
  const SelectedEstadioAcarreo(super.lngLat, this.props, {super.geometry});
  final EstadioAcarreoProps props;
}

class OchavaProps {
  const OchavaProps({required this.calles, this.rad = 5});

  final String calles;
  final int rad;

  factory OchavaProps.fromMap(Map<String, dynamic> m) {
    return OchavaProps(
      calles: (m['calles'] ?? '').toString(),
      rad: _asInt(m['rad']) > 0 ? _asInt(m['rad']) : 5,
    );
  }
}

class DrivewayProps {
  const DrivewayProps({
    required this.src,
    required this.yr,
    required this.acc,
    required this.nom,
  });

  final String src;
  final int yr;
  final String acc;
  final String nom;

  factory DrivewayProps.fromMap(Map<String, dynamic> m) {
    return DrivewayProps(
      src: (m['src'] ?? 'mly').toString(),
      yr: _asInt(m['yr']),
      acc: (m['acc'] ?? '').toString(),
      nom: (m['nom'] ?? '').toString(),
    );
  }
}

class Reserva5mProps {
  const Reserva5mProps({
    required this.kind,
    required this.src,
    required this.yr,
    this.rad = 5,
  });

  final String kind;
  final String src;
  final int yr;
  final int rad;

  factory Reserva5mProps.fromMap(Map<String, dynamic> m) {
    return Reserva5mProps(
      kind: (m['kind'] ?? 'reserved_5m').toString(),
      src: (m['src'] ?? 'mly').toString(),
      yr: _asInt(m['yr']),
      rad: _asInt(m['rad']) > 0 ? _asInt(m['rad']) : 5,
    );
  }
}

final class SelectedOchava extends SelectedFeature {
  const SelectedOchava(super.lngLat, this.props, {super.geometry});
  final OchavaProps props;
}

final class SelectedDriveway extends SelectedFeature {
  const SelectedDriveway(super.lngLat, this.props, {super.geometry});
  final DrivewayProps props;
}

final class SelectedReserva5m extends SelectedFeature {
  const SelectedReserva5m(super.lngLat, this.props, {super.geometry});
  final Reserva5mProps props;
}

/// Arbitrary map point selected for quick street-level inspection
/// (Street View, Mapillary, KartaView, Satellite, Mapa BA) at any coordinate.
final class SelectedPoint extends SelectedFeature {
  const SelectedPoint(
    super.lngLat, {
    this.label = '',
    super.geometry,
  });
  final String label;
}

String _parseLado(Object? raw) {
  final s = (raw ?? '').toString();
  if (s == 'I' || s == 'D') return s;
  return '';
}

int _asInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw) ?? 0;
  return 0;
}

int? _asNullableInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}

double _asDouble(Object? raw) {
  if (raw is double) return raw;
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw) ?? 0;
  return 0;
}

double? _asNullableDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is double) return raw;
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw);
  return null;
}
