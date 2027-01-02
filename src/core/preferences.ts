/**
 * Local preference & search-history persistence (theme/AMOLED, language, UI scale,
 * accessibility, back-exit behavior, visible & ordered layer chips, alert profiles,
 * tone/vibration/TTS, vehicle profile & Resident MiBA 300m anchor, coordinate format,
 * map orientation, offline mode, and last CABA map viewport).
 *
 * Kept at 100% JSON parity with `mobile/lib/data/preferences_repository.dart`.
 */
import { ALL_LAYER_CHIP_KEYS, type LayerChipKey } from '../types/parking.ts';
import type { AppLanguagePreference, CoordinateFormat } from './i18n.ts';

export interface MapViewport {
  lng: number;
  lat: number;
  zoom: number;
}

export type UiScale = 'normal' | 'large' | 'xlarge';
export type NearbyAnchorMode = 'auto' | 'gps' | 'search' | 'center';
export type ThemeModePref = 'system' | 'light' | 'dark';
export type BackExitBehavior = 'doubleTap' | 'confirmDialog' | 'instant';
export type AlertProfile = 'soft' | 'medium' | 'intense';
export type AlarmTone = 'default' | 'chime' | 'bell' | 'urgent';
export type VibrationPattern = 'off' | 'gentle' | 'rapidPulses' | 'continuous' | 'intense';
export type DuringCallBehavior = 'vibrateOnly' | 'softInEar' | 'normal';
export type UnitSystem = 'metric' | 'imperial';
export type VehicleProfile = 'car' | 'moto' | 'utility';
export type MapOrientation = 'northUp' | 'headingUp';
export type KeepScreenOnMode = 'never' | 'activeSession' | 'charging' | 'always';
export type PreferredNavApp = 'ask' | 'google_maps' | 'waze' | 'organic_maps' | 'osmand';
export type TtsAudioChannel = 'navigation' | 'media' | 'alarm';

export interface AlertProfileConfig {
  alarmTone: AlarmTone;
  alarmVolume: number;
  fadeInSeconds: number;
  vibrationPattern: VibrationPattern;
  vibrationOnly: boolean;
  soundAlerts: boolean;
  hapticAlerts: boolean;
  ttsAlerts: boolean;
}

export type AlertProfilesMap = Record<AlertProfile, AlertProfileConfig>;

export interface SearchHistoryItem {
  label: string;
  sub?: string;
  lat: number;
  lng: number;
  savedAtMs: number;
}

export interface StoredPreferences {
  // Appearance & language
  darkMode?: boolean;
  themeMode?: ThemeModePref;
  amoledBlack?: boolean;
  language?: AppLanguagePreference;
  unitSystem?: UnitSystem;
  backExitBehavior?: BackExitBehavior;
  // Screen, navigation & audio coexistence (transversal)
  keepScreenOnMode?: KeepScreenOnMode;
  autoDimSeconds?: number;
  preferredNavApp?: PreferredNavApp;
  ttsSpeechRate?: number;
  ttsVoiceName?: string;
  ttsAudioDucking?: boolean;
  ttsAudioChannel?: TtsAudioChannel;
  wifiOnlyHeavyDownloads?: boolean;
  cacheMaxMb?: number;
  // Parking stay, reminders & escalated/night/BT alerts
  stayHours?: number;
  remEnabled?: boolean;
  remLeadMin?: number;
  escalatedReminders?: boolean;
  secondaryLeadMin?: number;
  nightBeforeAlertEnabled?: boolean;
  nightBeforeAlertHour?: number;
  nightQuietModeEnabled?: boolean;
  nightQuietStartHour?: number;
  nightQuietEndHour?: number;
  snoozeMinutes?: number;
  pauseMusicOnAlarm?: boolean;
  duringCallBehavior?: DuringCallBehavior;
  btCarDisconnectReminder?: boolean;
  btCarDeviceName?: string;
  promptParkingNotePhoto?: boolean;
  autoOfferCalendarIcs?: boolean;
  alertProfile?: AlertProfile;
  alertProfiles?: Partial<AlertProfilesMap>;
  alarmTone?: AlarmTone;
  alarmToneUri?: string;
  alarmToneLabel?: string;
  alarmVolume?: number;
  fadeInSeconds?: number;
  vibrationPattern?: VibrationPattern;
  vibrationOnly?: boolean;
  ttsAlerts?: boolean;
  confirmFinishSession?: boolean;
  mapView?: MapViewport;
  // Nearby distance filter (adapted from Baquía Radar)
  nearbyEnabled?: boolean;
  nearbyRadiusMeters?: number;
  nearbyAnchor?: NearbyAnchorMode;
  // Vehicle profile, Resident MiBA 300 m, ideal-parking & thresholds
  vehicleProfile?: VehicleProfile;
  applyVehicleProfileToMap?: boolean;
  preferFreeOverMetered?: boolean;
  avoidNightCrimeZones?: boolean;
  weatherRainAlertEnabled?: boolean;
  weatherRainMinMm?: number;
  weatherWindAlertEnabled?: boolean;
  weatherWindMinKmh?: number;
  blinkayBudgetAlertEnabled?: boolean;
  blinkayMaxBudgetArs?: number;
  residentMibaEnabled?: boolean;
  residentMibaLat?: number;
  residentMibaLng?: number;
  residentMibaLabel?: string;
  // Map presentation & search history
  coordinateFormat?: CoordinateFormat;
  mapOrientation?: MapOrientation;
  saveSearchHistory?: boolean;
  // Layer chip customization (visibility + custom order)
  visibleLayerChips?: LayerChipKey[];
  layerChipOrder?: LayerChipKey[];
  layerChipsVersion?: number;
  // Accessibility & alerts (adapted from Baquía Radar / Alarm)
  uiScale?: UiScale;
  highContrast?: boolean;
  colorblindFriendly?: boolean;
  highlightSelectedElement?: boolean;
  reducedMotion?: boolean;
  hapticAlerts?: boolean;
  soundAlerts?: boolean;
  // Offline mode
  offlineMode?: boolean;
}

const PREFS_KEY = 'baquia_prefs_v1';
const SEARCH_HISTORY_KEY = 'baquia_search_history_v1';
const MAX_SEARCH_HISTORY = 12;
const CURRENT_CHIPS_VERSION = 4;
const V2_NEW_CHIPS: LayerChipKey[] = ['entornos', 'zonasRestringidas', 'extrasUrbanos'];
const V3_NEW_CHIPS: LayerChipKey[] = [
  'delitoAutomotor',
  'riesgoHidrico',
  'cortesTransito',
  'contenedores',
  'playasPublicas',
  'camarasControl',
  'cargadoresEv',
  'arboladoRiesgo',
  'estadiosAcarreo',
];
const V4_NEW_CHIPS: LayerChipKey[] = ['ochavas', 'driveways', 'reservas5m'];

const VALID_CHIP_SET = new Set<LayerChipKey>(ALL_LAYER_CHIP_KEYS);
const VALID_SCALES = new Set<UiScale>(['normal', 'large', 'xlarge']);
const VALID_ANCHORS = new Set<NearbyAnchorMode>(['auto', 'gps', 'search', 'center']);
const VALID_THEME_MODES = new Set<ThemeModePref>(['system', 'light', 'dark']);
const VALID_LANGUAGES = new Set<AppLanguagePreference>(['system', 'es', 'en', 'pt']);
const VALID_UNIT_SYSTEMS = new Set<UnitSystem>(['metric', 'imperial']);
const VALID_BACK_EXITS = new Set<BackExitBehavior>(['doubleTap', 'confirmDialog', 'instant']);
const VALID_ALERT_PROFILES = new Set<AlertProfile>(['soft', 'medium', 'intense']);
const VALID_ALARM_TONES = new Set<AlarmTone>(['default', 'chime', 'bell', 'urgent']);
const VALID_VIBRATION_PATTERNS = new Set<VibrationPattern>(['off', 'gentle', 'rapidPulses', 'continuous', 'intense']);
const VALID_DURING_CALL = new Set<DuringCallBehavior>(['vibrateOnly', 'softInEar', 'normal']);
const VALID_VEHICLE_PROFILES = new Set<VehicleProfile>(['car', 'moto', 'utility']);
const VALID_COORD_FORMATS = new Set<CoordinateFormat>(['decimal', 'dms']);
const VALID_MAP_ORIENTATIONS = new Set<MapOrientation>(['northUp', 'headingUp']);
const VALID_KEEP_SCREEN_MODES = new Set<KeepScreenOnMode>(['never', 'activeSession', 'charging', 'always']);
const VALID_NAV_APPS = new Set<PreferredNavApp>(['ask', 'google_maps', 'waze', 'organic_maps', 'osmand']);
const VALID_TTS_CHANNELS = new Set<TtsAudioChannel>(['navigation', 'media', 'alarm']);

export const DEFAULT_CABA_VIEW: MapViewport = {
  lng: -58.4027,
  lat: -34.5917,
  zoom: 15,
};

export function defaultAlertProfileConfig(profile: AlertProfile): AlertProfileConfig {
  if (profile === 'soft') {
    return {
      alarmTone: 'chime',
      alarmVolume: 0.6,
      fadeInSeconds: 15,
      vibrationPattern: 'gentle',
      vibrationOnly: false,
      soundAlerts: true,
      hapticAlerts: true,
      ttsAlerts: false,
    };
  }
  if (profile === 'intense') {
    return {
      alarmTone: 'urgent',
      alarmVolume: 1.0,
      fadeInSeconds: 0,
      vibrationPattern: 'intense',
      vibrationOnly: false,
      soundAlerts: true,
      hapticAlerts: true,
      ttsAlerts: true,
    };
  }
  return {
    alarmTone: 'default',
    alarmVolume: 0.85,
    fadeInSeconds: 5,
    vibrationPattern: 'rapidPulses',
    vibrationOnly: false,
    soundAlerts: true,
    hapticAlerts: true,
    ttsAlerts: false,
  };
}

export function resolveAlertProfiles(
  saved?: Partial<AlertProfilesMap>,
): AlertProfilesMap {
  return {
    soft: { ...defaultAlertProfileConfig('soft'), ...(saved?.soft ?? {}) },
    medium: { ...defaultAlertProfileConfig('medium'), ...(saved?.medium ?? {}) },
    intense: { ...defaultAlertProfileConfig('intense'), ...(saved?.intense ?? {}) },
  };
}

export function isAlertProfileCustomized(
  saved: Partial<AlertProfilesMap> | undefined,
  profile: AlertProfile,
): boolean {
  const resolved = resolveAlertProfiles(saved)[profile];
  const def = defaultAlertProfileConfig(profile);
  return (
    resolved.alarmTone !== def.alarmTone ||
    Math.abs(resolved.alarmVolume - def.alarmVolume) >= 0.001 ||
    resolved.fadeInSeconds !== def.fadeInSeconds ||
    resolved.vibrationPattern !== def.vibrationPattern ||
    resolved.vibrationOnly !== def.vibrationOnly ||
    resolved.soundAlerts !== def.soundAlerts ||
    resolved.hapticAlerts !== def.hapticAlerts ||
    resolved.ttsAlerts !== def.ttsAlerts
  );
}

export function alertProfilePreset(profile: AlertProfile): Pick<
  StoredPreferences,
  | 'alertProfile'
  | 'alarmTone'
  | 'alarmVolume'
  | 'fadeInSeconds'
  | 'vibrationPattern'
  | 'vibrationOnly'
  | 'soundAlerts'
  | 'hapticAlerts'
  | 'ttsAlerts'
> {
  return {
    alertProfile: profile,
    ...defaultAlertProfileConfig(profile),
  };
}

export interface AlertProfilePatch extends AlertProfileConfig {
  alertProfile?: AlertProfile;
  alertProfiles: AlertProfilesMap;
}

export function applyAlertProfile(
  current: Pick<StoredPreferences, 'alertProfile' | 'alertProfiles'>,
  target: AlertProfile,
): AlertProfilePatch & { alertProfile: AlertProfile } {
  const profiles = resolveAlertProfiles(current.alertProfiles);
  const cfg = profiles[target];
  return {
    alertProfile: target,
    alertProfiles: profiles,
    alarmTone: cfg.alarmTone,
    alarmVolume: cfg.alarmVolume,
    fadeInSeconds: cfg.fadeInSeconds,
    vibrationPattern: cfg.vibrationPattern,
    vibrationOnly: cfg.vibrationOnly,
    soundAlerts: cfg.soundAlerts,
    hapticAlerts: cfg.hapticAlerts,
    ttsAlerts: cfg.ttsAlerts,
  };
}

export function saveAlertProfileConfig(
  current: {
    alertProfile: AlertProfile;
    alertProfiles?: Partial<AlertProfilesMap>;
    alarmTone: AlarmTone;
    alarmVolume?: number;
    fadeInSeconds?: number;
    vibrationPattern: VibrationPattern;
    vibrationOnly: boolean;
    soundAlerts: boolean;
    hapticAlerts: boolean;
    ttsAlerts: boolean;
  },
  patch?: Partial<AlertProfileConfig>,
): AlertProfilePatch {
  const def = defaultAlertProfileConfig(current.alertProfile);
  const nextVibrationOnly = patch?.vibrationOnly ?? current.vibrationOnly;
  let nextHaptic = patch?.hapticAlerts ?? current.hapticAlerts;
  let nextVibPattern = patch?.vibrationPattern ?? current.vibrationPattern;
  if (patch?.vibrationOnly === true) {
    nextHaptic = true;
    if (nextVibPattern === 'off') {
      nextVibPattern = 'gentle';
    }
  }
  const rawVol = patch?.alarmVolume ?? current.alarmVolume ?? def.alarmVolume;
  const rawFade = patch?.fadeInSeconds ?? current.fadeInSeconds ?? def.fadeInSeconds;
  const nextCfg: AlertProfileConfig = {
    alarmTone: patch?.alarmTone ?? current.alarmTone,
    alarmVolume: Number(Math.max(0.1, Math.min(1, rawVol)).toFixed(2)),
    fadeInSeconds: Math.max(0, Math.min(60, Math.round(rawFade))),
    vibrationPattern: nextVibPattern,
    vibrationOnly: nextVibrationOnly,
    soundAlerts: patch?.soundAlerts ?? current.soundAlerts,
    hapticAlerts: nextHaptic,
    ttsAlerts: patch?.ttsAlerts ?? current.ttsAlerts,
  };
  const profiles = resolveAlertProfiles(current.alertProfiles);
  profiles[current.alertProfile] = nextCfg;
  return {
    alertProfiles: profiles,
    ...nextCfg,
  };
}

export function resetAlertProfiles(
  current: {
    alertProfile: AlertProfile;
    alertProfiles?: Partial<AlertProfilesMap>;
  },
  all = false,
): AlertProfilePatch & { alertProfile: AlertProfile } {
  const profiles = all
    ? resolveAlertProfiles(undefined)
    : {
        ...resolveAlertProfiles(current.alertProfiles),
        [current.alertProfile]: defaultAlertProfileConfig(current.alertProfile),
      };
  const cfg = profiles[current.alertProfile];
  return {
    alertProfile: current.alertProfile,
    alertProfiles: profiles,
    alarmTone: cfg.alarmTone,
    alarmVolume: cfg.alarmVolume,
    fadeInSeconds: cfg.fadeInSeconds,
    vibrationPattern: cfg.vibrationPattern,
    vibrationOnly: cfg.vibrationOnly,
    soundAlerts: cfg.soundAlerts,
    hapticAlerts: cfg.hapticAlerts,
    ttsAlerts: cfg.ttsAlerts,
  };
}

function sanitizeAlertProfileConfig(
  raw: unknown,
  fallback: AlertProfileConfig,
): AlertProfileConfig | undefined {
  if (!raw || typeof raw !== 'object') return undefined;
  const obj = raw as Record<string, unknown>;
  const vol =
    typeof obj.alarmVolume === 'number' && Number.isFinite(obj.alarmVolume)
      ? Number(Math.max(0.1, Math.min(1, obj.alarmVolume)).toFixed(2))
      : fallback.alarmVolume;
  const fade =
    typeof obj.fadeInSeconds === 'number' && Number.isFinite(obj.fadeInSeconds)
      ? Math.max(0, Math.min(60, Math.round(obj.fadeInSeconds)))
      : fallback.fadeInSeconds;
  return {
    alarmTone:
      typeof obj.alarmTone === 'string' && VALID_ALARM_TONES.has(obj.alarmTone as AlarmTone)
        ? (obj.alarmTone as AlarmTone)
        : fallback.alarmTone,
    alarmVolume: vol,
    fadeInSeconds: fade,
    vibrationPattern:
      typeof obj.vibrationPattern === 'string' &&
      VALID_VIBRATION_PATTERNS.has(obj.vibrationPattern as VibrationPattern)
        ? (obj.vibrationPattern as VibrationPattern)
        : fallback.vibrationPattern,
    vibrationOnly:
      typeof obj.vibrationOnly === 'boolean' ? obj.vibrationOnly : fallback.vibrationOnly,
    soundAlerts:
      typeof obj.soundAlerts === 'boolean' ? obj.soundAlerts : fallback.soundAlerts,
    hapticAlerts:
      typeof obj.hapticAlerts === 'boolean' ? obj.hapticAlerts : fallback.hapticAlerts,
    ttsAlerts:
      typeof obj.ttsAlerts === 'boolean' ? obj.ttsAlerts : fallback.ttsAlerts,
  };
}

function isInsideCaba(lat: number, lng: number): boolean {
  return (
    Number.isFinite(lat) &&
    Number.isFinite(lng) &&
    lat >= -34.72 &&
    lat <= -34.51 &&
    lng >= -58.55 &&
    lng <= -58.32
  );
}

function clampViewport(v: unknown): MapViewport | undefined {
  if (!v || typeof v !== 'object') return undefined;
  const obj = v as Record<string, unknown>;
  const lng = Number(obj.lng);
  const lat = Number(obj.lat);
  const zoom = Number(obj.zoom);
  if (!Number.isFinite(lng) || !Number.isFinite(lat) || !Number.isFinite(zoom)) return undefined;
  if (!isInsideCaba(lat, lng)) return undefined;
  return {
    lng: Number(lng.toFixed(5)),
    lat: Number(lat.toFixed(5)),
    zoom: Math.max(11, Math.min(18.5, Number(zoom.toFixed(2)))),
  };
}

export function sanitizePreferences(raw: unknown): StoredPreferences {
  if (!raw || typeof raw !== 'object') return {};
  const p = raw as Record<string, unknown>;
  const out: StoredPreferences = {};
  if (typeof p.darkMode === 'boolean') out.darkMode = p.darkMode;
  if (typeof p.themeMode === 'string' && VALID_THEME_MODES.has(p.themeMode as ThemeModePref)) {
    out.themeMode = p.themeMode as ThemeModePref;
  }
  if (typeof p.amoledBlack === 'boolean') out.amoledBlack = p.amoledBlack;
  if (typeof p.language === 'string' && VALID_LANGUAGES.has(p.language as AppLanguagePreference)) {
    out.language = p.language as AppLanguagePreference;
  }
  if (typeof p.unitSystem === 'string' && VALID_UNIT_SYSTEMS.has(p.unitSystem as UnitSystem)) {
    out.unitSystem = p.unitSystem as UnitSystem;
  }
  if (typeof p.backExitBehavior === 'string') {
    const normBackExit = normalizeCrossAppBackExit(p.backExitBehavior);
    if (normBackExit) {
      out.backExitBehavior = normBackExit;
    }
  }

  if (typeof p.stayHours === 'number' && Number.isFinite(p.stayHours) && p.stayHours >= 1 && p.stayHours <= 24) {
    out.stayHours = Math.round(p.stayHours);
  }
  if (typeof p.remEnabled === 'boolean') out.remEnabled = p.remEnabled;
  if (typeof p.remLeadMin === 'number' && Number.isFinite(p.remLeadMin) && p.remLeadMin >= 5 && p.remLeadMin <= 720) {
    out.remLeadMin = Math.round(p.remLeadMin);
  }
  if (typeof p.alertProfile === 'string' && VALID_ALERT_PROFILES.has(p.alertProfile as AlertProfile)) {
    out.alertProfile = p.alertProfile as AlertProfile;
  }
  if (p.alertProfiles && typeof p.alertProfiles === 'object') {
    const rawMap = p.alertProfiles as Record<string, unknown>;
    const parsedProfiles: Partial<AlertProfilesMap> = {};
    for (const id of ['soft', 'medium', 'intense'] as AlertProfile[]) {
      const cfg = sanitizeAlertProfileConfig(rawMap[id], defaultAlertProfileConfig(id));
      if (cfg) parsedProfiles[id] = cfg;
    }
    if (Object.keys(parsedProfiles).length > 0) {
      out.alertProfiles = parsedProfiles;
    }
  }
  if (typeof p.alarmTone === 'string' && VALID_ALARM_TONES.has(p.alarmTone as AlarmTone)) {
    out.alarmTone = p.alarmTone as AlarmTone;
  }
  if (typeof p.alarmToneUri === 'string' && p.alarmToneUri.trim().length > 0) {
    const trimmedUri = p.alarmToneUri.trim().slice(0, 512);
    if (!trimmedUri.toLowerCase().startsWith('blob:')) {
      out.alarmToneUri = trimmedUri;
    }
  }
  if (typeof p.alarmToneLabel === 'string' && p.alarmToneLabel.trim().length > 0) {
    out.alarmToneLabel = p.alarmToneLabel.trim().slice(0, 120);
  }
  if (typeof p.alarmVolume === 'number' && Number.isFinite(p.alarmVolume)) {
    out.alarmVolume = Number(Math.max(0.1, Math.min(1, p.alarmVolume)).toFixed(2));
  }
  if (typeof p.fadeInSeconds === 'number' && Number.isFinite(p.fadeInSeconds)) {
    out.fadeInSeconds = Math.max(0, Math.min(60, Math.round(p.fadeInSeconds)));
  }
  if (
    typeof p.vibrationPattern === 'string' &&
    VALID_VIBRATION_PATTERNS.has(p.vibrationPattern as VibrationPattern)
  ) {
    out.vibrationPattern = p.vibrationPattern as VibrationPattern;
  }
  if (typeof p.vibrationOnly === 'boolean') out.vibrationOnly = p.vibrationOnly;
  if (typeof p.ttsAlerts === 'boolean') out.ttsAlerts = p.ttsAlerts;
  if (typeof p.confirmFinishSession === 'boolean') out.confirmFinishSession = p.confirmFinishSession;

  const mv = clampViewport(p.mapView);
  if (mv) out.mapView = mv;

  if (typeof p.nearbyEnabled === 'boolean') out.nearbyEnabled = p.nearbyEnabled;
  if (typeof p.nearbyRadiusMeters === 'number' && Number.isFinite(p.nearbyRadiusMeters)) {
    out.nearbyRadiusMeters = Math.max(100, Math.min(3000, Math.round(p.nearbyRadiusMeters / 50) * 50));
  }
  if (typeof p.nearbyAnchor === 'string' && VALID_ANCHORS.has(p.nearbyAnchor as NearbyAnchorMode)) {
    out.nearbyAnchor = p.nearbyAnchor as NearbyAnchorMode;
  }

  if (
    typeof p.vehicleProfile === 'string' &&
    VALID_VEHICLE_PROFILES.has(p.vehicleProfile as VehicleProfile)
  ) {
    out.vehicleProfile = p.vehicleProfile as VehicleProfile;
  }
  if (typeof p.residentMibaEnabled === 'boolean') out.residentMibaEnabled = p.residentMibaEnabled;
  if (typeof p.residentMibaLat === 'number' && typeof p.residentMibaLng === 'number') {
    if (isInsideCaba(p.residentMibaLat, p.residentMibaLng)) {
      out.residentMibaLat = Number(p.residentMibaLat.toFixed(5));
      out.residentMibaLng = Number(p.residentMibaLng.toFixed(5));
      if (typeof p.residentMibaLabel === 'string' && p.residentMibaLabel.trim().length > 0) {
        out.residentMibaLabel = p.residentMibaLabel.trim().slice(0, 120);
      }
    }
  }

  if (
    typeof p.coordinateFormat === 'string' &&
    VALID_COORD_FORMATS.has(p.coordinateFormat as CoordinateFormat)
  ) {
    out.coordinateFormat = p.coordinateFormat as CoordinateFormat;
  }
  if (
    typeof p.mapOrientation === 'string' &&
    VALID_MAP_ORIENTATIONS.has(p.mapOrientation as MapOrientation)
  ) {
    out.mapOrientation = p.mapOrientation as MapOrientation;
  }
  if (typeof p.saveSearchHistory === 'boolean') out.saveSearchHistory = p.saveSearchHistory;

  if (
    typeof p.keepScreenOnMode === 'string' &&
    VALID_KEEP_SCREEN_MODES.has(p.keepScreenOnMode as KeepScreenOnMode)
  ) {
    out.keepScreenOnMode = p.keepScreenOnMode as KeepScreenOnMode;
  }
  if (typeof p.autoDimSeconds === 'number' && Number.isFinite(p.autoDimSeconds)) {
    const allowedDims = [0, 30, 60, 120];
    out.autoDimSeconds = allowedDims.includes(Math.round(p.autoDimSeconds))
      ? Math.round(p.autoDimSeconds)
      : 0;
  }
  if (
    typeof p.preferredNavApp === 'string' &&
    VALID_NAV_APPS.has(p.preferredNavApp as PreferredNavApp)
  ) {
    out.preferredNavApp = p.preferredNavApp as PreferredNavApp;
  }
  if (typeof p.ttsSpeechRate === 'number' && Number.isFinite(p.ttsSpeechRate)) {
    out.ttsSpeechRate = Number(Math.max(0.75, Math.min(1.4, p.ttsSpeechRate)).toFixed(2));
  }
  if (typeof p.ttsVoiceName === 'string' && p.ttsVoiceName.trim().length > 0) {
    out.ttsVoiceName = p.ttsVoiceName.trim().slice(0, 80);
  }
  if (typeof p.ttsAudioDucking === 'boolean') out.ttsAudioDucking = p.ttsAudioDucking;
  if (
    typeof p.ttsAudioChannel === 'string' &&
    VALID_TTS_CHANNELS.has(p.ttsAudioChannel as TtsAudioChannel)
  ) {
    out.ttsAudioChannel = p.ttsAudioChannel as TtsAudioChannel;
  }
  if (typeof p.wifiOnlyHeavyDownloads === 'boolean') {
    out.wifiOnlyHeavyDownloads = p.wifiOnlyHeavyDownloads;
  }
  if (typeof p.cacheMaxMb === 'number' && Number.isFinite(p.cacheMaxMb)) {
    const presets = [50, 100, 150, 250, 500];
    let best = presets[0];
    let minDiff = Math.abs(p.cacheMaxMb - best);
    for (const preset of presets) {
      const diff = Math.abs(p.cacheMaxMb - preset);
      if (diff < minDiff) {
        best = preset;
        minDiff = diff;
      }
    }
    out.cacheMaxMb = best;
  }
  if (typeof p.escalatedReminders === 'boolean') out.escalatedReminders = p.escalatedReminders;
  if (typeof p.secondaryLeadMin === 'number' && Number.isFinite(p.secondaryLeadMin)) {
    out.secondaryLeadMin = Math.max(5, Math.min(120, Math.round(p.secondaryLeadMin)));
  }
  if (typeof p.nightBeforeAlertEnabled === 'boolean') {
    out.nightBeforeAlertEnabled = p.nightBeforeAlertEnabled;
  }
  if (typeof p.nightBeforeAlertHour === 'number' && Number.isFinite(p.nightBeforeAlertHour)) {
    out.nightBeforeAlertHour = Math.max(18, Math.min(23, Math.round(p.nightBeforeAlertHour)));
  }
  if (typeof p.nightQuietModeEnabled === 'boolean') {
    out.nightQuietModeEnabled = p.nightQuietModeEnabled;
  }
  if (typeof p.nightQuietStartHour === 'number' && Number.isFinite(p.nightQuietStartHour)) {
    out.nightQuietStartHour = Math.max(0, Math.min(23, Math.round(p.nightQuietStartHour)));
  }
  if (typeof p.nightQuietEndHour === 'number' && Number.isFinite(p.nightQuietEndHour)) {
    out.nightQuietEndHour = Math.max(0, Math.min(23, Math.round(p.nightQuietEndHour)));
  }
  if (typeof p.snoozeMinutes === 'number' && Number.isFinite(p.snoozeMinutes)) {
    const rounded = Math.round(p.snoozeMinutes);
    out.snoozeMinutes = [5, 10, 15].includes(rounded) ? rounded : 10;
  }
  if (typeof p.pauseMusicOnAlarm === 'boolean') {
    out.pauseMusicOnAlarm = p.pauseMusicOnAlarm;
  }
  if (
    typeof p.duringCallBehavior === 'string' &&
    VALID_DURING_CALL.has(p.duringCallBehavior as DuringCallBehavior)
  ) {
    out.duringCallBehavior = p.duringCallBehavior as DuringCallBehavior;
  }
  if (typeof p.btCarDisconnectReminder === 'boolean') {
    out.btCarDisconnectReminder = p.btCarDisconnectReminder;
  }
  if (typeof p.btCarDeviceName === 'string' && p.btCarDeviceName.trim().length > 0) {
    out.btCarDeviceName = p.btCarDeviceName.trim().slice(0, 80);
  }
  if (typeof p.promptParkingNotePhoto === 'boolean') {
    out.promptParkingNotePhoto = p.promptParkingNotePhoto;
  }
  if (typeof p.autoOfferCalendarIcs === 'boolean') {
    out.autoOfferCalendarIcs = p.autoOfferCalendarIcs;
  }
  if (typeof p.applyVehicleProfileToMap === 'boolean') {
    out.applyVehicleProfileToMap = p.applyVehicleProfileToMap;
  }
  if (typeof p.preferFreeOverMetered === 'boolean') {
    out.preferFreeOverMetered = p.preferFreeOverMetered;
  }
  if (typeof p.avoidNightCrimeZones === 'boolean') {
    out.avoidNightCrimeZones = p.avoidNightCrimeZones;
  }
  if (typeof p.weatherRainAlertEnabled === 'boolean') {
    out.weatherRainAlertEnabled = p.weatherRainAlertEnabled;
  }
  if (typeof p.weatherRainMinMm === 'number' && Number.isFinite(p.weatherRainMinMm)) {
    out.weatherRainMinMm = Math.max(1, Math.min(30, Math.round(p.weatherRainMinMm)));
  }
  if (typeof p.weatherWindAlertEnabled === 'boolean') {
    out.weatherWindAlertEnabled = p.weatherWindAlertEnabled;
  }
  if (typeof p.weatherWindMinKmh === 'number' && Number.isFinite(p.weatherWindMinKmh)) {
    out.weatherWindMinKmh = Math.max(20, Math.min(100, Math.round(p.weatherWindMinKmh)));
  }
  if (typeof p.blinkayBudgetAlertEnabled === 'boolean') {
    out.blinkayBudgetAlertEnabled = p.blinkayBudgetAlertEnabled;
  }
  if (typeof p.blinkayMaxBudgetArs === 'number' && Number.isFinite(p.blinkayMaxBudgetArs)) {
    out.blinkayMaxBudgetArs = Math.max(500, Math.min(50000, Math.round(p.blinkayMaxBudgetArs / 500) * 500));
  }

  const savedVer = typeof p.layerChipsVersion === 'number' ? p.layerChipsVersion : 1;
  if (Array.isArray(p.visibleLayerChips)) {
    const seen = new Set<LayerChipKey>();
    for (const item of p.visibleLayerChips) {
      if (typeof item === 'string' && VALID_CHIP_SET.has(item as LayerChipKey)) {
        seen.add(item as LayerChipKey);
      }
    }
    if (savedVer < 2) {
      for (const added of V2_NEW_CHIPS) seen.add(added);
    }
    if (savedVer < 3) {
      for (const added of V3_NEW_CHIPS) seen.add(added);
    }
    if (savedVer < 4) {
      for (const added of V4_NEW_CHIPS) seen.add(added);
    }
    out.visibleLayerChips = ALL_LAYER_CHIP_KEYS.filter((k) => seen.has(k));
    out.layerChipsVersion = CURRENT_CHIPS_VERSION;
  }

  if (Array.isArray(p.layerChipOrder)) {
    const seen = new Set<LayerChipKey>();
    const ordered: LayerChipKey[] = [];
    for (const item of p.layerChipOrder) {
      if (typeof item === 'string' && VALID_CHIP_SET.has(item as LayerChipKey) && !seen.has(item as LayerChipKey)) {
        seen.add(item as LayerChipKey);
        ordered.push(item as LayerChipKey);
      }
    }
    for (const k of ALL_LAYER_CHIP_KEYS) {
      if (!seen.has(k)) ordered.push(k);
    }
    out.layerChipOrder = ordered;
  }

  if (typeof p.uiScale === 'string' && VALID_SCALES.has(p.uiScale as UiScale)) {
    out.uiScale = p.uiScale as UiScale;
  }
  if (typeof p.highContrast === 'boolean') out.highContrast = p.highContrast;
  if (typeof p.colorblindFriendly === 'boolean') out.colorblindFriendly = p.colorblindFriendly;
  if (typeof p.highlightSelectedElement === 'boolean') {
    out.highlightSelectedElement = p.highlightSelectedElement;
  }
  if (typeof p.reducedMotion === 'boolean') out.reducedMotion = p.reducedMotion;
  if (typeof p.hapticAlerts === 'boolean') out.hapticAlerts = p.hapticAlerts;
  if (typeof p.soundAlerts === 'boolean') out.soundAlerts = p.soundAlerts;
  if (typeof p.offlineMode === 'boolean') out.offlineMode = p.offlineMode;
  return out;
}

export function loadPreferences(): StoredPreferences {
  try {
    const raw = window.localStorage.getItem(PREFS_KEY);
    if (!raw) return {};
    return sanitizePreferences(JSON.parse(raw));
  } catch {
    return {};
  }
}

export const BAQUIA_ECOSYSTEM_BACKUP_SCHEMA = 'baquia-ecosystem-backup';
export const BAQUIA_ECOSYSTEM_BACKUP_VERSION = 1;

export type BaquiaBackupSourceApp = 'parking' | 'alarm' | 'radar' | 'unknown';

export interface ParsedPreferencesImport {
  preferences: StoredPreferences;
  isFullParkingBackup: boolean;
  sourceApp: BaquiaBackupSourceApp;
}

function snapAutoDimSeconds(seconds: number): number {
  if (!Number.isFinite(seconds) || seconds <= 0) return 0;
  const presets = [30, 60, 120];
  let best = presets[0];
  let minDiff = Math.abs(seconds - best);
  for (const p of presets) {
    const diff = Math.abs(seconds - p);
    if (diff < minDiff) {
      best = p;
      minDiff = diff;
    }
  }
  return best;
}

function normalizeCrossAppPreferredNavApp(raw: unknown): PreferredNavApp | undefined {
  if (typeof raw !== 'string') return undefined;
  switch (raw) {
    case 'ask':
      return 'ask';
    case 'google_maps':
    case 'googleMaps':
      return 'google_maps';
    case 'waze':
      return 'waze';
    case 'organic_maps':
    case 'organicMaps':
      return 'organic_maps';
    case 'osmand':
      return 'osmand';
    default:
      return undefined;
  }
}

function normalizeCrossAppBackExit(raw: unknown): BackExitBehavior | undefined {
  if (typeof raw !== 'string') return undefined;
  switch (raw) {
    case 'doubleTap':
    case 'double_tap':
      return 'doubleTap';
    case 'confirmDialog':
    case 'confirm_dialog':
      return 'confirmDialog';
    case 'instant':
    case 'immediate':
      return 'instant';
    default:
      return undefined;
  }
}

function isPortableAlarmToneUri(uri: string | undefined): boolean {
  if (!uri) return false;
  const trimmed = uri.trim();
  if (trimmed.length === 0) return false;
  const lower = trimmed.toLowerCase();
  return !lower.startsWith('web-audio://') && !lower.startsWith('blob:');
}

export function buildParkingSharedBackup(prefs: StoredPreferences): Record<string, unknown> {
  const shared: Record<string, unknown> = {};
  if (prefs.themeMode !== undefined) shared.themeMode = prefs.themeMode;
  else if (prefs.darkMode !== undefined) shared.themeMode = prefs.darkMode ? 'dark' : 'light';
  if (prefs.amoledBlack !== undefined) shared.amoledBlack = prefs.amoledBlack;
  if (prefs.language !== undefined) shared.language = prefs.language;
  if (prefs.unitSystem !== undefined) shared.unitSystem = prefs.unitSystem;
  if (prefs.coordinateFormat !== undefined) shared.coordinateFormat = prefs.coordinateFormat;
  if (prefs.mapOrientation !== undefined) shared.mapOrientation = prefs.mapOrientation;
  if (prefs.preferredNavApp !== undefined) shared.preferredNavApp = prefs.preferredNavApp;
  if (prefs.keepScreenOnMode !== undefined) shared.keepScreenOnMode = prefs.keepScreenOnMode;
  if (prefs.autoDimSeconds !== undefined) shared.autoDimSeconds = prefs.autoDimSeconds;
  if (prefs.backExitBehavior !== undefined) shared.backExitBehavior = prefs.backExitBehavior;
  if (prefs.wifiOnlyHeavyDownloads !== undefined) {
    shared.wifiOnlyHeavyDownloads = prefs.wifiOnlyHeavyDownloads;
  }
  if (prefs.cacheMaxMb !== undefined) shared.cacheMaxMb = prefs.cacheMaxMb;
  if (prefs.offlineMode !== undefined) shared.offlineMode = prefs.offlineMode;
  if (prefs.uiScale !== undefined) shared.uiScale = prefs.uiScale;
  if (prefs.highContrast !== undefined) shared.highContrast = prefs.highContrast;
  if (prefs.colorblindFriendly !== undefined) shared.colorblindFriendly = prefs.colorblindFriendly;
  if (prefs.reducedMotion !== undefined) shared.reducedMotion = prefs.reducedMotion;
  if (prefs.alertProfile !== undefined) shared.alertProfile = prefs.alertProfile;
  if (prefs.alarmVolume !== undefined) shared.alarmVolume = prefs.alarmVolume;
  if (prefs.fadeInSeconds !== undefined) shared.fadeInSeconds = prefs.fadeInSeconds;
  if (prefs.vibrationPattern !== undefined) shared.vibrationPattern = prefs.vibrationPattern;
  if (prefs.vibrationOnly !== undefined) shared.vibrationOnly = prefs.vibrationOnly;
  if (prefs.hapticAlerts !== undefined) shared.hapticAlerts = prefs.hapticAlerts;
  if (prefs.soundAlerts !== undefined) shared.soundAlerts = prefs.soundAlerts;
  if (prefs.ttsAlerts !== undefined) shared.ttsAlerts = prefs.ttsAlerts;
  if (prefs.ttsSpeechRate !== undefined) shared.ttsSpeechRate = prefs.ttsSpeechRate;
  if (prefs.ttsVoiceName !== undefined) shared.ttsVoiceName = prefs.ttsVoiceName;
  if (prefs.ttsAudioDucking !== undefined) shared.ttsAudioDucking = prefs.ttsAudioDucking;
  if (prefs.ttsAudioChannel !== undefined) shared.ttsAudioChannel = prefs.ttsAudioChannel;
  if (prefs.pauseMusicOnAlarm !== undefined) shared.pauseMusicOnAlarm = prefs.pauseMusicOnAlarm;
  if (prefs.duringCallBehavior !== undefined) shared.duringCallBehavior = prefs.duringCallBehavior;
  if (prefs.nightQuietModeEnabled !== undefined) {
    shared.nightQuietModeEnabled = prefs.nightQuietModeEnabled;
  }
  if (prefs.nightQuietStartHour !== undefined) {
    shared.nightQuietStartHour = prefs.nightQuietStartHour;
  }
  if (prefs.nightQuietEndHour !== undefined) {
    shared.nightQuietEndHour = prefs.nightQuietEndHour;
  }
  if (prefs.snoozeMinutes !== undefined) shared.snoozeMinutes = prefs.snoozeMinutes;
  if (isPortableAlarmToneUri(prefs.alarmToneUri)) {
    shared.alarmToneUri = prefs.alarmToneUri;
    if (prefs.alarmToneLabel) shared.alarmToneLabel = prefs.alarmToneLabel;
  }
  if (prefs.vehicleProfile !== undefined) shared.vehicleProfile = prefs.vehicleProfile;
  if (prefs.btCarDeviceName !== undefined) shared.btCarDeviceName = prefs.btCarDeviceName;
  return shared;
}

function mapSharedOrForeignToParking(raw: Record<string, unknown>): StoredPreferences {
  const mapped: Record<string, unknown> = {};

  // Theme
  const rawTheme = raw.themeMode ?? raw.themePreference;
  if (rawTheme === 'system' || rawTheme === 'light' || rawTheme === 'dark') {
    mapped.themeMode = rawTheme;
    if (rawTheme === 'dark') mapped.darkMode = true;
    else if (rawTheme === 'light') mapped.darkMode = false;
  } else if (typeof raw.darkTheme === 'boolean') {
    mapped.themeMode = raw.darkTheme ? 'dark' : 'light';
    mapped.darkMode = raw.darkTheme;
  } else if (typeof raw.darkMode === 'boolean') {
    mapped.darkMode = raw.darkMode;
  }
  if (typeof raw.amoledBlack === 'boolean') mapped.amoledBlack = raw.amoledBlack;

  // Language ('auto' in Radar -> 'system' in Parking)
  const rawLang = raw.language ?? raw.languagePreference ?? raw.languageCode;
  if (rawLang === 'auto' || rawLang === 'system') mapped.language = 'system';
  else if (rawLang === 'es' || rawLang === 'en' || rawLang === 'pt') mapped.language = rawLang;

  // Units, coordinates, map orientation, nav app
  if (raw.unitSystem === 'metric' || raw.unitSystem === 'imperial') {
    mapped.unitSystem = raw.unitSystem;
  }
  if (raw.coordinateFormat === 'decimal' || raw.coordinateFormat === 'dms') {
    mapped.coordinateFormat = raw.coordinateFormat;
  }
  const rawOrient = raw.mapOrientation ?? raw.mapOrientationMode;
  if (rawOrient === 'northUp' || rawOrient === 'headingUp') {
    mapped.mapOrientation = rawOrient;
  } else if (rawOrient === 'manualLocked') {
    mapped.mapOrientation = 'northUp';
  }
  const navApp = normalizeCrossAppPreferredNavApp(raw.preferredNavApp);
  if (navApp) mapped.preferredNavApp = navApp;

  // Display, screen awake, exit, storage, offline, accessibility
  if (typeof raw.keepScreenOnMode === 'string') mapped.keepScreenOnMode = raw.keepScreenOnMode;
  if (typeof raw.autoDimSeconds === 'number' && Number.isFinite(raw.autoDimSeconds)) {
    mapped.autoDimSeconds = snapAutoDimSeconds(raw.autoDimSeconds);
  }
  const backExit = normalizeCrossAppBackExit(raw.backExitBehavior);
  if (backExit) mapped.backExitBehavior = backExit;
  if (typeof raw.wifiOnlyHeavyDownloads === 'boolean') {
    mapped.wifiOnlyHeavyDownloads = raw.wifiOnlyHeavyDownloads;
  }
  if (typeof raw.cacheMaxMb === 'number' && Number.isFinite(raw.cacheMaxMb)) {
    mapped.cacheMaxMb = raw.cacheMaxMb;
  }
  if (typeof raw.offlineMode === 'boolean') mapped.offlineMode = raw.offlineMode;
  if (typeof raw.uiScale === 'string') mapped.uiScale = raw.uiScale;
  if (typeof raw.highContrast === 'boolean') mapped.highContrast = raw.highContrast;
  if (typeof raw.colorblindFriendly === 'boolean') {
    mapped.colorblindFriendly = raw.colorblindFriendly;
  }
  if (typeof raw.reducedMotion === 'boolean') mapped.reducedMotion = raw.reducedMotion;

  // Alert profile, audio, vibration, TTS
  const rawProfile = raw.alertProfile ?? raw.alarmProfile;
  if (rawProfile === 'soft' || rawProfile === 'medium' || rawProfile === 'intense') {
    mapped.alertProfile = rawProfile;
  }
  if (typeof raw.alarmVolume === 'number' && Number.isFinite(raw.alarmVolume)) {
    mapped.alarmVolume = raw.alarmVolume;
  }
  if (typeof raw.fadeInSeconds === 'number' && Number.isFinite(raw.fadeInSeconds)) {
    mapped.fadeInSeconds = raw.fadeInSeconds;
  }
  if (typeof raw.vibrationPattern === 'string') mapped.vibrationPattern = raw.vibrationPattern;
  if (typeof raw.vibrationOnly === 'boolean') mapped.vibrationOnly = raw.vibrationOnly;

  const rawHaptic = raw.hapticAlerts ?? raw.vibrateAlerts;
  if (typeof rawHaptic === 'boolean') {
    mapped.hapticAlerts = rawHaptic;
    if (mapped.vibrationPattern === undefined) {
      mapped.vibrationPattern = rawHaptic ? 'rapidPulses' : 'off';
    }
  } else if (typeof raw.vibrationPattern === 'string') {
    mapped.hapticAlerts = raw.vibrationPattern !== 'off';
  }
  const rawSound = raw.soundAlerts ?? raw.beepAlertsEnabled;
  if (typeof rawSound === 'boolean') {
    mapped.soundAlerts = rawSound;
  } else if (typeof raw.vibrationOnly === 'boolean') {
    mapped.soundAlerts = !raw.vibrationOnly;
  }
  const rawTts = raw.ttsAlerts ?? raw.ttsEnabled ?? raw.voiceAlertsEnabled;
  if (typeof rawTts === 'boolean') mapped.ttsAlerts = rawTts;

  if (typeof raw.ttsSpeechRate === 'number' && Number.isFinite(raw.ttsSpeechRate)) {
    mapped.ttsSpeechRate = raw.ttsSpeechRate;
  }
  if (typeof raw.ttsVoiceName === 'string' && raw.ttsVoiceName.trim().length > 0) {
    mapped.ttsVoiceName = raw.ttsVoiceName.trim();
  }
  if (typeof raw.ttsAudioDucking === 'boolean') mapped.ttsAudioDucking = raw.ttsAudioDucking;
  if (typeof raw.ttsAudioChannel === 'string') mapped.ttsAudioChannel = raw.ttsAudioChannel;
  if (typeof raw.pauseMusicOnAlarm === 'boolean') mapped.pauseMusicOnAlarm = raw.pauseMusicOnAlarm;
  if (typeof raw.duringCallBehavior === 'string') mapped.duringCallBehavior = raw.duringCallBehavior;

  // Quiet hours & snooze
  if (typeof raw.nightQuietModeEnabled === 'boolean') {
    mapped.nightQuietModeEnabled = raw.nightQuietModeEnabled;
  }
  if (typeof raw.nightQuietStartHour === 'number') {
    mapped.nightQuietStartHour = raw.nightQuietStartHour;
  }
  if (typeof raw.nightQuietEndHour === 'number') {
    mapped.nightQuietEndHour = raw.nightQuietEndHour;
  }
  if (typeof raw.snoozeMinutes === 'number') mapped.snoozeMinutes = raw.snoozeMinutes;

  // Portable tone URI
  if (typeof raw.alarmToneUri === 'string' && isPortableAlarmToneUri(raw.alarmToneUri)) {
    mapped.alarmToneUri = raw.alarmToneUri.trim();
    if (typeof raw.alarmToneLabel === 'string' && raw.alarmToneLabel.trim().length > 0) {
      mapped.alarmToneLabel = raw.alarmToneLabel.trim();
    }
  }

  // Vehicle profile ('truck' in Radar -> 'utility' in Parking) & BT car name
  if (raw.vehicleProfile === 'car' || raw.vehicleProfile === 'moto' || raw.vehicleProfile === 'utility') {
    mapped.vehicleProfile = raw.vehicleProfile;
  } else if (raw.vehicleProfile === 'truck') {
    mapped.vehicleProfile = 'utility';
  }
  const rawBt = raw.btCarDeviceName ?? raw.bluetoothCarName;
  if (typeof rawBt === 'string' && rawBt.trim().length > 0) {
    mapped.btCarDeviceName = rawBt.trim();
  }

  const sanitized = sanitizePreferences(mapped);

  // Keep the selected alertProfile's config synchronized with imported alert values
  if (
    sanitized.alertProfile !== undefined ||
    sanitized.alarmVolume !== undefined ||
    sanitized.fadeInSeconds !== undefined ||
    sanitized.vibrationPattern !== undefined ||
    sanitized.vibrationOnly !== undefined ||
    sanitized.soundAlerts !== undefined ||
    sanitized.hapticAlerts !== undefined ||
    sanitized.ttsAlerts !== undefined
  ) {
    const pid: AlertProfile = sanitized.alertProfile ?? 'medium';
    const profiles = resolveAlertProfiles();
    const baseCfg = profiles[pid];
    profiles[pid] = {
      ...baseCfg,
      ...(sanitized.alarmVolume !== undefined ? { alarmVolume: sanitized.alarmVolume } : {}),
      ...(sanitized.fadeInSeconds !== undefined ? { fadeInSeconds: sanitized.fadeInSeconds } : {}),
      ...(sanitized.vibrationPattern !== undefined
        ? { vibrationPattern: sanitized.vibrationPattern }
        : {}),
      ...(sanitized.vibrationOnly !== undefined ? { vibrationOnly: sanitized.vibrationOnly } : {}),
      ...(sanitized.soundAlerts !== undefined ? { soundAlerts: sanitized.soundAlerts } : {}),
      ...(sanitized.hapticAlerts !== undefined ? { hapticAlerts: sanitized.hapticAlerts } : {}),
      ...(sanitized.ttsAlerts !== undefined ? { ttsAlerts: sanitized.ttsAlerts } : {}),
    };
    sanitized.alertProfiles = profiles;
  }

  return sanitized;
}

export function savePreferencesPatch(
  patch: Partial<StoredPreferences> & {
    clearResidentMiba?: boolean;
    clearAlarmToneUri?: boolean;
    clearTtsVoiceName?: boolean;
    clearBtCarDeviceName?: boolean;
  },
): void {
  try {
    const current = loadPreferences();
    const {
      clearResidentMiba,
      clearAlarmToneUri,
      clearTtsVoiceName,
      clearBtCarDeviceName,
      ...restPatch
    } = patch;
    const base: Record<string, unknown> = { ...current, ...restPatch };
    if (clearResidentMiba) {
      delete base.residentMibaLat;
      delete base.residentMibaLng;
      delete base.residentMibaLabel;
      base.residentMibaEnabled = false;
    }
    if (clearAlarmToneUri || (typeof patch.alarmToneUri === 'string' && patch.alarmToneUri.trim() === '')) {
      delete base.alarmToneUri;
      delete base.alarmToneLabel;
    }
    if (clearTtsVoiceName || (typeof patch.ttsVoiceName === 'string' && patch.ttsVoiceName.trim() === '')) {
      delete base.ttsVoiceName;
    }
    if (
      clearBtCarDeviceName ||
      (typeof patch.btCarDeviceName === 'string' && patch.btCarDeviceName.trim() === '')
    ) {
      delete base.btCarDeviceName;
    }
    if (patch.visibleLayerChips !== undefined) {
      base.layerChipsVersion = CURRENT_CHIPS_VERSION;
    }
    const merged: StoredPreferences = sanitizePreferences(base);
    window.localStorage.setItem(PREFS_KEY, JSON.stringify(merged));
  } catch {
    // ignore storage quota or private mode failures
  }
}

export function replaceAllPreferences(prefs: StoredPreferences): StoredPreferences {
  const input: StoredPreferences =
    prefs.visibleLayerChips !== undefined && prefs.layerChipsVersion === undefined
      ? { ...prefs, layerChipsVersion: CURRENT_CHIPS_VERSION }
      : prefs;
  const sanitized = sanitizePreferences(input);
  try {
    window.localStorage.setItem(PREFS_KEY, JSON.stringify(sanitized));
  } catch {
    // ignore
  }
  return sanitized;
}

export function clearAllPreferences(): void {
  try {
    window.localStorage.removeItem(PREFS_KEY);
  } catch {
    // ignore
  }
}

export function exportPreferencesJson(
  prefs: StoredPreferences,
  options?: { compact?: boolean },
): string {
  const prepared: StoredPreferences = {
    ...prefs,
    ...(prefs.visibleLayerChips !== undefined && prefs.layerChipsVersion === undefined
      ? { layerChipsVersion: CURRENT_CHIPS_VERSION }
      : {}),
  };
  const sanitized = sanitizePreferences(prepared);
  // Strip volatile browser blob sentinel URI on export/cloud backup so Android never receives a dead URI.
  if (sanitized.alarmToneUri && !isPortableAlarmToneUri(sanitized.alarmToneUri)) {
    delete sanitized.alarmToneUri;
    delete sanitized.alarmToneLabel;
  }
  const payload = {
    schema: BAQUIA_ECOSYSTEM_BACKUP_SCHEMA,
    schemaVersion: BAQUIA_ECOSYSTEM_BACKUP_VERSION,
    sourceApp: 'parking' as const,
    app: 'baquia-estacionar',
    version: 1,
    exportedAt: new Date().toISOString(),
    shared: buildParkingSharedBackup(sanitized),
    apps: {
      parking: {
        version: 1,
        preferences: sanitized,
      },
    },
    preferences: sanitized,
  };
  return options?.compact ? JSON.stringify(payload) : JSON.stringify(payload, null, 2);
}

export function parseImportedPreferencesEnvelope(text: string): ParsedPreferencesImport {
  const parsed = JSON.parse(text) as Record<string, unknown>;
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new Error('Archivo de configuración inválido.');
  }

  // 1. Unified Baquía Ecosystem Backup format (`schema: "baquia-ecosystem-backup"`)
  if (parsed.schema === BAQUIA_ECOSYSTEM_BACKUP_SCHEMA) {
    const version = typeof parsed.schemaVersion === 'number' ? parsed.schemaVersion : 1;
    if (version > BAQUIA_ECOSYSTEM_BACKUP_VERSION) {
      throw new Error(`Versión de respaldo no soportada (${version}).`);
    }
    const rawSource = parsed.sourceApp;
    const sourceApp: BaquiaBackupSourceApp =
      rawSource === 'parking' || rawSource === 'alarm' || rawSource === 'radar'
        ? rawSource
        : 'unknown';
    const apps =
      parsed.apps && typeof parsed.apps === 'object'
        ? (parsed.apps as Record<string, unknown>)
        : undefined;
    const parkingSection =
      apps?.parking && typeof apps.parking === 'object'
        ? (apps.parking as Record<string, unknown>)
        : undefined;
    const parkingPrefsRaw =
      parkingSection?.preferences && typeof parkingSection.preferences === 'object'
        ? parkingSection.preferences
        : parsed.preferences && typeof parsed.preferences === 'object'
          ? parsed.preferences
          : undefined;

    if (parkingPrefsRaw) {
      const sanitized = sanitizePreferences(parkingPrefsRaw);
      if (Object.keys(sanitized).length > 0) {
        return {
          preferences: sanitized,
          isFullParkingBackup: true,
          sourceApp: 'parking',
        };
      }
    }

    const sharedRaw =
      parsed.shared && typeof parsed.shared === 'object'
        ? (parsed.shared as Record<string, unknown>)
        : undefined;
    if (sharedRaw) {
      const mapped = mapSharedOrForeignToParking(sharedRaw);
      if (Object.keys(mapped).length > 0) {
        return {
          preferences: mapped,
          isFullParkingBackup: false,
          sourceApp,
        };
      }
    }
    throw new Error('El archivo no contiene preferencias compatibles con Baquía Estacionar.');
  }

  // 2. Legacy GPS_Parking format (`app: "baquia-estacionar"` or `{ preferences: ... }`)
  if (parsed.preferences && typeof parsed.preferences === 'object') {
    const sanitized = sanitizePreferences(parsed.preferences);
    if (Object.keys(sanitized).length === 0) {
      throw new Error('El archivo no contiene preferencias válidas de Baquía Estacionar.');
    }
    return {
      preferences: sanitized,
      isFullParkingBackup: true,
      sourceApp: 'parking',
    };
  }

  // 3. Legacy GPS_Radar (`schema: "baquia-radar-config-v1"`) or Legacy GPS_Alarm (`settings: { ... }`)
  if (parsed.settings && typeof parsed.settings === 'object') {
    const settingsObj = parsed.settings as Record<string, unknown>;
    const isRadar =
      parsed.schema === 'baquia-radar-config-v1' ||
      'speedToleranceKmh' in settingsObj ||
      'enabledTypes' in settingsObj;
    const mapped = mapSharedOrForeignToParking(settingsObj);
    if (Object.keys(mapped).length === 0) {
      throw new Error('El archivo no contiene preferencias compatibles con Baquía Estacionar.');
    }
    return {
      preferences: mapped,
      isFullParkingBackup: false,
      sourceApp: isRadar ? 'radar' : 'alarm',
    };
  }

  // 4. Bare preferences object (direct Parking JSON or cross-app map)
  const sanitizedDirect = sanitizePreferences(parsed);
  if (Object.keys(sanitizedDirect).length > 0) {
    return {
      preferences: sanitizedDirect,
      isFullParkingBackup: true,
      sourceApp: 'parking',
    };
  }
  const mappedFallback = mapSharedOrForeignToParking(parsed);
  if (Object.keys(mappedFallback).length > 0) {
    return {
      preferences: mappedFallback,
      isFullParkingBackup: false,
      sourceApp: 'unknown',
    };
  }
  throw new Error('El archivo no contiene preferencias válidas de Baquía Estacionar.');
}

export function parseImportedPreferencesJson(text: string): StoredPreferences {
  return parseImportedPreferencesEnvelope(text).preferences;
}

export function loadSearchHistory(): SearchHistoryItem[] {
  try {
    const raw = window.localStorage.getItem(SEARCH_HISTORY_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    const items: SearchHistoryItem[] = [];
    for (const item of parsed) {
      if (!item || typeof item !== 'object') continue;
      const obj = item as Record<string, unknown>;
      const label = typeof obj.label === 'string' ? obj.label.trim().slice(0, 120) : '';
      const lat = Number(obj.lat);
      const lng = Number(obj.lng);
      const savedAtMs = Number(obj.savedAtMs) || Date.now();
      if (!label || !isInsideCaba(lat, lng)) continue;
      items.push({
        label,
        sub: typeof obj.sub === 'string' && obj.sub.trim() ? obj.sub.trim().slice(0, 120) : undefined,
        lat: Number(lat.toFixed(5)),
        lng: Number(lng.toFixed(5)),
        savedAtMs,
      });
      if (items.length >= MAX_SEARCH_HISTORY) break;
    }
    return items;
  } catch {
    return [];
  }
}

export function addSearchHistoryEntry(entry: Omit<SearchHistoryItem, 'savedAtMs'>): SearchHistoryItem[] {
  if (!entry.label.trim() || !isInsideCaba(entry.lat, entry.lng)) {
    return loadSearchHistory();
  }
  const cleanLabel = entry.label.trim().slice(0, 120);
  const key = cleanLabel.toLowerCase();
  const prev = loadSearchHistory().filter((item) => item.label.toLowerCase() !== key);
  const next: SearchHistoryItem[] = [
    {
      label: cleanLabel,
      sub: entry.sub?.trim() ? entry.sub.trim().slice(0, 120) : undefined,
      lat: Number(entry.lat.toFixed(5)),
      lng: Number(entry.lng.toFixed(5)),
      savedAtMs: Date.now(),
    },
    ...prev,
  ].slice(0, MAX_SEARCH_HISTORY);
  try {
    window.localStorage.setItem(SEARCH_HISTORY_KEY, JSON.stringify(next));
  } catch {
    // ignore
  }
  return next;
}

export function clearSearchHistory(): void {
  try {
    window.localStorage.removeItem(SEARCH_HISTORY_KEY);
  } catch {
    // ignore
  }
}
