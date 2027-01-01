export type RuleCode = 0 | 1 | 2 | 3 | 4 | 5 | 6;

export interface HolidayItem {
  fecha: string; // YYYY-MM-DD
  nombre: string;
  tipo: string;
}

export interface BarrioIndexItem {
  name: string;
  comuna: number;
  center: [number, number]; // [lng, lat]
  veredas: number;
  medido: number;
}

export interface LayerVisibility {
  veredas: boolean;
  busZones: boolean;
  garages: boolean;
  cajones: boolean;
  entornos: boolean;
  zonasRestringidas: boolean;
  extrasUrbanos: boolean;
  mapillary: boolean;
  ciclovias: boolean;
  metrobus: boolean;
  community: boolean;
  onlyMapillaryAlerts: boolean;
  delitoAutomotor: boolean;
  riesgoHidrico: boolean;
  cortesTransito: boolean;
  contenedores: boolean;
  playasPublicas: boolean;
  camarasControl: boolean;
  cargadoresEv: boolean;
  arboladoRiesgo: boolean;
  estadiosAcarreo: boolean;
  ochavas: boolean;
  driveways: boolean;
  reservas5m: boolean;
}

export type LayerChipKey = keyof LayerVisibility;

export const ALL_LAYER_CHIP_KEYS: LayerChipKey[] = [
  'veredas',
  'busZones',
  'garages',
  'cajones',
  'entornos',
  'zonasRestringidas',
  'extrasUrbanos',
  'mapillary',
  'ciclovias',
  'metrobus',
  'community',
  'onlyMapillaryAlerts',
  'delitoAutomotor',
  'riesgoHidrico',
  'cortesTransito',
  'contenedores',
  'playasPublicas',
  'camarasControl',
  'cargadoresEv',
  'arboladoRiesgo',
  'estadiosAcarreo',
  'ochavas',
  'driveways',
  'reservas5m',
];

export const LAYER_CHIP_LABELS: Record<LayerChipKey, string> = {
  veredas: 'Veredas',
  busZones: 'Paradas ±10m',
  garages: 'Garajes (P)',
  cajones: 'Cajones/Taxis',
  entornos: 'Entornos',
  zonasRestringidas: 'Centro/Peat.',
  extrasUrbanos: 'Ferias/Decks',
  mapillary: 'Carteles calle',
  ciclovias: 'Ciclovías',
  metrobus: 'Metrobus',
  community: 'Comunidad',
  onlyMapillaryAlerts: '⚠ Solo alertas',
  delitoAutomotor: 'Delito auto',
  riesgoHidrico: 'Inundable',
  cortesTransito: 'Cortes/Obras',
  contenedores: 'Contenedores',
  playasPublicas: 'Playas púb.',
  camarasControl: 'Cámaras',
  cargadoresEv: 'Cargadores EV',
  arboladoRiesgo: 'Arbolado',
  estadiosAcarreo: 'Estadios/Grúa',
  ochavas: 'Ochavas 5m',
  driveways: 'Portones/Garajes',
  reservas5m: 'Reservas 5m',
};

export type BusStopVerif = 'mly_osm' | 'mly' | 'osm' | 'osm_mly' | 'osm_only' | 'gcba_2019';

export interface VeredaProps {
  id: string | number;
  calle: string;
  tipo: string;
  sent: string;
  lado: 'I' | 'D' | '';
  alt: string;
  par: string;
  barrio: string;
  com: number;
  rule: RuleCode;
  tar: '' | 'simple' | 'progresiva';
  tzon: string;
  exc: number;
  cic: number;
  cics: number;
  mb: number;
  f6594: number;
  bus: number;
  caj: number;
  tax: number;
  osm: string;
  conf: number;
  mnp: number;
  mcic: number;
  mcnf: number;
  conv?: number; // 0=normal, 1=calle de convivencia (prohib. 24h salvo dársenas), 2=peatonal, 3=convivencia con dársenas/medido
}

export interface BusZoneProps {
  calle: string;
  altura: string;
  lado: string;
  barrio: string;
  lineas: string;
  long_m?: number;
  src?: string;
  verif?: BusStopVerif | string;
  mly_yr?: number;
  osm_yr?: number;
}

export interface GarageProps {
  nombre: string;
  dir: string;
  barrio: string;
  tipo: string;
  pisos: number;
  fee: string;
  horas: string;
  cap: string;
  src: string;
}

export interface CajonProps {
  kind: 'carga_descarga' | 'parada_taxi' | 'cajon_motos';
  label: string;
  horario: string;
  calle: string;
  barrio: string;
  src: string;
}

export interface MapillarySignProps {
  id: string;
  cat:
    | 'no_parking'
    | 'no_parking_time'
    | 'no_stopping'
    | 'ciclovia_remapped'
    | 'parking_info'
    | 'disabled_parking';
  ov: string;
  yr: number;
  yr0: number;
  recent: number;
  dir: number;
  ang: number;
  dist: number;
  calle: string;
  lado: string;
  altura: string;
  barrio: string;
  near_cic: number;
  ave_crn: number;
  status: string;
  tp?: number; // 1 = paired with complementary time-restriction plate
  tw?: number; // 1 = paired with tow-away zone plate
  sh?: string; // official curb schedule hint ('ave_7_21' | 'med_8_20' | 'prohib_24h' | 'check_sign')
}

export interface OchavaProps {
  calles: string;
  rad: number;
}

export interface DrivewayProps {
  src: 'mly' | 'osm' | string;
  yr: number;
  acc: string;
  nom: string;
}

export interface Reserva5mProps {
  kind: 'disabled_5m' | 'reserved_5m' | string;
  src: 'mly' | 'osm' | string;
  yr: number;
  rad: number;
}

export type SignReportCategory =
  | 'no_parking'
  | 'no_stopping'
  | 'yellow_curb'
  | 'reserved_5m'
  | 'bus_bay'
  | 'ciclovia'
  | 'metered_change'
  | 'garage_closed'
  | 'allowed_change'
  | 'other';

export const CATEGORY_LABELS: Record<SignReportCategory, string> = {
  no_parking: 'Cartel Prohibido Estacionar',
  no_stopping: 'Prohibido Estacionar y Detenerse',
  yellow_curb: 'Cordón amarillo pintado',
  reserved_5m: 'Reserva 5 m / Discapacidad (sin patente)',
  bus_bay: 'Parada de colectivo / cajón pintado',
  ciclovia: 'Ciclovía / bicisenda nueva',
  metered_change: 'Cambio en Estacionamiento Medido',
  garage_closed: 'Garage cerrado / cambio de acceso',
  allowed_change: 'Ahora permitido estacionar',
  other: 'Otra novedad en la cuadra',
};

export type SignReportSchedule =
  | '24h'
  | 'weekdays_7_21'
  | 'weekdays_8_20'
  | 'weekdays_7_19'
  | 'metered'
  | 'other';

export interface SignReport {
  id: string;
  ownerId: string;
  authorName: string;
  isPublic: boolean;
  lat: number;
  lng: number;
  street: string;
  altura: string;
  lado: 'I' | 'D' | '';
  barrio: string;
  category: SignReportCategory;
  schedule: SignReportSchedule;
  note: string;
  createdAtMs: number;
}

export interface SignReportVote {
  id: string;
  ownerId: string;
  reportId: string;
  vote: 'confirm' | 'gone';
  createdAtMs: number;
}

export type ParkingAlarmMode = 'auto' | 'rule_change' | 'custom_time';

export interface ParkingSession {
  id: string;
  ownerId: string;
  lat: number;
  lng: number;
  street: string;
  altura: string;
  lado: 'I' | 'D' | '';
  barrio: string;
  rule: RuleCode;
  tarifa: '' | 'simple' | 'progresiva';
  blinkayAddress: string;
  parkedAtMs: number;
  stayHours: number;
  reminderEnabled: boolean;
  reminderLeadMin: number;
  nextChangeMs: number;
  note: string;
  active: boolean;
  /** Optional exact planned departure timestamp (fixed schedule / calendar mode, client-side). */
  plannedEndMs?: number;
  /** How the alarm trigger is calculated (defaults to 'auto' = earliest of rule change vs stay end). */
  alarmMode?: ParkingAlarmMode;
  /** Optional exact alarm trigger timestamp when alarmMode === 'custom_time' (client-side). */
  customAlarmAtMs?: number;
}

export type EntornoKind =
  | 'escuela'
  | 'salud'
  | 'emergencia'
  | 'paso_nivel'
  | 'subte'
  | 'banco'
  | 'embajada';

export interface EntornoProps {
  kind: EntornoKind;
  nombre: string;
  dir: string;
  barrio: string;
  sub: string;
  sched: 'school' | '24h' | '24h_ns' | '24h_nc' | 'banco' | 'embajada' | string;
  rad: number;
  mly?: number;
  src?: string;
}

export interface ZonaRestringidaProps {
  kind: 'area_ambiental' | string;
  nombre: string;
  horario: string;
  ley: string;
  sched: string;
}

export type ViaRestringidaKind = 'convivencia' | 'carril_exclusivo' | 'puente_tunel';

export interface ViaRestringidaProps {
  kind: ViaRestringidaKind;
  nombre: string;
  horario: string;
  ley: string;
  sched: string;
}

export type ExtraUrbanoKind = 'feria' | 'deck' | 'ecobici';

export interface ExtraUrbanoProps {
  kind: ExtraUrbanoKind;
  nombre: string;
  dir: string;
  barrio: string;
  dia?: string;
  dow?: number;
  h0?: number;
  h1?: number;
  horario: string;
  cap?: string;
  src?: string;
}

export interface DelitoAutomotorProps {
  id: string;
  tot: number;
  dia: number;
  noc: number;
  robo: number;
  hurto: number;
  niv: number;
  niv_d: number;
  niv_n: number;
  barrio: string;
  per?: string;
}

export interface RiesgoHidricoProps {
  id: string;
  kind: 'cuenca_hidrica' | 'sector_critico' | 'sector_monitoreo' | string;
  nombre: string;
  detalle: string;
  comuna?: string;
  sup_m2?: number;
  src?: string;
}

export interface CorteObraProps {
  id: string;
  kind: 'obra_vial' | 'corte_vivo' | string;
  nombre: string;
  detalle: string;
  horario: string;
  src?: string;
}

export interface ContenedorProps {
  kind: 'humedo' | 'verde' | string;
  dir: string;
  barrio: string;
  eq: string;
}

export interface PlayaPublicaProps {
  nombre: string;
  tipo: string;
  dir: string;
  barrio: string;
  src?: string;
}

export interface CamaraControlProps {
  id: string;
  tipo: string;
  dir: string;
  src?: string;
}

export interface CargadorEvProps {
  nombre: string;
  op: string;
  conn: string;
  dir: string;
  barrio: string;
  acceso: string;
  horas: string;
  cap: string;
  src?: string;
}

export interface ArboladoRiesgoProps {
  id: string;
  cnt: number;
  max_h: number;
  esp: string;
  niv: number;
  com?: string;
}

export interface EstadioAcarreoProps {
  kind: 'estadio' | 'estadio_zona' | 'playa_acarreo' | string;
  nombre: string;
  dir: string;
  barrio: string;
  horario: string;
  src?: string;
}

export interface SimpleGeoJsonGeometry {
  type: string;
  coordinates: unknown;
}

export type SelectedFeature =
  | {
      type: 'vereda';
      props: VeredaProps;
      lngLat: [number, number];
      contextAlerts?: string[];
      geometry?: SimpleGeoJsonGeometry | null;
    }
  | { type: 'bus'; props: BusZoneProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'garage'; props: GarageProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'cajon'; props: CajonProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'entorno'; props: EntornoProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | {
      type: 'zona_restringida';
      props: ZonaRestringidaProps;
      lngLat: [number, number];
      geometry?: SimpleGeoJsonGeometry | null;
    }
  | {
      type: 'via_restringida';
      props: ViaRestringidaProps;
      lngLat: [number, number];
      geometry?: SimpleGeoJsonGeometry | null;
    }
  | { type: 'extra_urbano'; props: ExtraUrbanoProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'mapillary'; props: MapillarySignProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'report'; report: SignReport; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'delito_automotor'; props: DelitoAutomotorProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'riesgo_hidrico'; props: RiesgoHidricoProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'corte_obra'; props: CorteObraProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'contenedor'; props: ContenedorProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'playa_publica'; props: PlayaPublicaProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'camara_control'; props: CamaraControlProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'cargador_ev'; props: CargadorEvProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'arbolado_riesgo'; props: ArboladoRiesgoProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'estadio_acarreo'; props: EstadioAcarreoProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'ochava'; props: OchavaProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'driveway'; props: DrivewayProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | { type: 'reserva_5m'; props: Reserva5mProps; lngLat: [number, number]; geometry?: SimpleGeoJsonGeometry | null }
  | null;
