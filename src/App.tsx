import { Suspense, lazy, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { User } from 'firebase/auth';
import {
  AlertTriangle,
  Bell,
  BellOff,
  BellRing,
  CalendarPlus,
  Car,
  CheckCircle2,
  ChevronDown,
  ChevronUp,
  Clock,
  Compass,
  Copy,
  CreditCard,
  ExternalLink,
  Flag,
  Footprints,
  Lock,
  LogIn,
  LogOut,
  MapPin,
  Moon,
  RefreshCw,
  Route,
  Search,
  Settings,
  Sun,
  Target,
  ThumbsDown,
  ThumbsUp,
  Trash2,
  WifiOff,
  X,
} from 'lucide-react';
import { normalizeBaquiaSearchQuery } from '@baquia/kit/core';
import {
  playWebAlertTone,
  speakWebTts,
  triggerWebVibration,
} from '@baquia/kit/web-kit/audioAlerts';
import { ParkingMap, type ParkingMapHandle } from './components/ParkingMap';
import { StreetInspectBar, StreetRouteContext } from './components/StreetInspectBar';
import { ParkHereModal, type WebParkHereDraft, type WebParkHereSubmitData } from './components/ParkHereModal';
import { LegalScrollwrapModal } from './components/LegalScrollwrapModal';
import type { ParkingSettingsState } from './components/SettingsModal';
import { downloadParkingReminderIcs } from './core/calendarIcs';
import {
  calculateParkingRoute,
  computeRouteBounds,
  formatRouteDistance,
  formatRouteDuration,
  type ParkingRouteMode,
  type ParkingRouteResult,
} from './core/routing';
import { buildPreferredNavLink } from './core/streetLinks';
import {
  getClockStatus,
  getOfficialNowMs,
  syncFromGpsTimestamp,
  syncOfficialClock,
  syncOfficialClockIfStale,
  type ClockStatus,
} from './core/officialClock';
import {
  artDateTimeToEpochMs,
  buildHolidayMap,
  calcBlinkayCost,
  computeFeriaDowStates,
  computeSessionAlarmTarget,
  evalFeriaWindow,
  evalRegimeWindow,
  evaluateVeredaWindow,
  fmtArtDayTag,
  fmtArtHM,
  fmtArtShort,
  fmtDuration,
  formatCabaAddress,
  formatCabaBarrio,
  formatCabaPlaceName,
  formatFeriaWeeklyDay,
  formatFeriaWeeklySchedule,
  formatGarageTitle,
  isSelectedFeatureVisibleInLayers,
  resolveHolidayName,
  normalizeStreetForBlinkay,
  resolveCajonAddress,
  resolveViaTitleAndSubtitle,
  toArtParts,
} from './core/parkingRules';
import { LayerSwatch } from './components/LayerSwatch';
import {
  DEFAULT_CABA_VIEW,
  addSearchHistoryEntry,
  clearAllPreferences,
  clearSearchHistory,
  exportPreferencesJson,
  loadPreferences,
  loadSearchHistory,
  parseImportedPreferencesEnvelope,
  replaceAllPreferences,
  resolveAlertProfiles,
  savePreferencesPatch,
  type AlarmTone,
  type MapViewport,
  type SearchHistoryItem,
  type StoredPreferences,
  type VibrationPattern,
} from './core/preferences';
import {
  localizeLayerChipLabel,
  localizeParkingText,
  localizeReportCategory,
  localizeReportSchedule,
  localizeRuleLabel,
  resolveAppLang,
  t,
  type AppLang,
} from './core/i18n';
import barriosJson from './data/barrios_index.json';
import feriadosJson from './data/feriados_ar.json';
import {
  hasPriorFirebaseSession,
  loadFirebaseClient,
  markAuthHint,
  type FirebaseClientModule,
} from './firebase/lazyClient';
import {
  ALL_LAYER_CHIP_KEYS,
  type BarrioIndexItem,
  type EntornoKind,
  type HolidayItem,
  type LayerChipKey,
  type LayerVisibility,
  type ParkingSession,
  type RuleCode,
  type SelectedFeature,
  type SignReport,
  type SignReportCategory,
  type SignReportSchedule,
} from './types/parking';

const ReportModal = lazy(() => import('./components/ReportModal'));
const MapillaryValidationCard = lazy(() => import('./components/MapillaryValidationCard'));
const SettingsModal = lazy(() => import('./components/SettingsModal'));
const ADMIN_EMAIL = 'tomasvullo@gmail.com';

function tr(lang: AppLang, copy: Record<AppLang, string>): string {
  switch (lang) {
    case 'en':
      return copy.en;
    case 'pt':
      return copy.pt;
    case 'es':
      return copy.es;
  }
}

function haversineMeters(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  return 6_371_000 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

interface ToastItem {
  id: number;
  title: string;
  body: string;
  tone: 'info' | 'warn' | 'danger' | 'ok';
  actionHref?: string;
  actionLabel?: string;
}

interface ReportVoteSummary {
  confirm: number;
  gone: number;
  mine?: 'confirm' | 'gone';
  loading?: boolean;
  loadedAtMs: number;
}

interface CachedGeocodeEntry {
  lng: number;
  lat: number;
  ts: number;
}

interface CabaClimaSnapshot {
  ok: boolean;
  rainMm: number;
  maxRain6h: number;
  windKmh: number;
  gustKmh: number;
  rainAlert: boolean;
  windAlert: boolean;
  stormActive: boolean;
  source: string;
}

const DEFAULT_LAYERS: LayerVisibility = {
  veredas: true,
  busZones: true,
  garages: true,
  cajones: true,
  entornos: true,
  zonasRestringidas: true,
  extrasUrbanos: true,
  mapillary: true,
  ciclovias: true,
  metrobus: true,
  community: false,
  onlyMapillaryAlerts: false,
  delitoAutomotor: false,
  riesgoHidrico: false,
  cortesTransito: false,
  contenedores: false,
  playasPublicas: false,
  camarasControl: false,
  cargadoresEv: false,
  arboladoRiesgo: false,
  estadiosAcarreo: false,
  ochavas: false,
  driveways: false,
  reservas5m: false,
};

const ENTORNO_META: Record<
  EntornoKind,
  { title: string; law: string; scheduleLabel: string; note: string; noSignRequired?: boolean }
> = {
  escuela: {
    title: 'Establecimiento Educativo (±10 m / Sube y Baja)',
    law: 'Ley 2.148 Art. 7.1.9 inc. l.2 · Art. 7.1.23 · Ley 6.546',
    scheduleLabel: 'Días hábiles en horario de clase (ref. 7–19 h)',
    note: 'Prohibido estacionar ±10 m de la entrada en horas de clase (con cartel/cordón). Más de 200 escuelas cuentan además con dársena "Sube y Baja" más extensa delimitada entre discos.',
  },
  salud: {
    title: 'Hospital / Centro de Salud (±10 m)',
    law: 'Ley 2.148 Art. 7.1.9 inc. l.1 y l.8',
    scheduleLabel: 'Todos los días · 24 horas',
    note: 'Prohibido estacionar ±10 m a cada lado de la entrada y frente a tomas de agua para camiones cisterna.',
  },
  emergencia: {
    title: 'Comisaría / Cuartel de Bomberos',
    law: 'Ley 2.148 Art. 7.1.9 inc. g · Art. 7.1.7 · Art. 7.1.12',
    scheduleLabel: '24 horas · Prohibido estacionar Y detenerse',
    note: 'Rige sin necesidad de cartel vertical e incluye la acera de enfrente cuando la calzada es angosta para maniobrar.',
    noSignRequired: true,
  },
  paso_nivel: {
    title: 'Paso Ferroviario a Nivel (±50 m)',
    law: 'Ley 2.148 Art. 7.1.9 inc. b',
    scheduleLabel: 'Todos los días · 24 horas',
    note: 'Prohibido estacionar a menos de 50 metros a cada lado de las vías (100 m totales de restricción por cruce).',
  },
  subte: {
    title: 'Boca de Subte',
    law: 'Ley 2.148 Art. 7.1.9 inc. k · Art. 7.1.12',
    scheduleLabel: 'Todos los días · 24 horas',
    note: 'Prohibido estacionar frente a bocas de acceso al subterráneo. No requiere señalización vertical para multar.',
    noSignRequired: true,
  },
  banco: {
    title: 'Institución Bancaria (±10 m)',
    law: 'Ley 2.148 Art. 7.1.9 inc. l.5 · Art. 7.1.7',
    scheduleLabel: 'Días hábiles 10:00–15:00 h (atención al público)',
    note: 'Durante el horario bancario está prohibido estacionar ±10 m y tampoco se admite la detención (salvo caudales/servicios).',
  },
  embajada: {
    title: 'Embajada / Consulado (Reserva)',
    law: 'Ley 2.148 Cap. 7.2 Art. 7.2.2 inc. b y 7.2.3',
    scheduleLabel: 'Días hábiles en horario de atención (ref. 9–17 h)',
    note: 'Reserva señalizada frente a la entrada principal (o arteria próxima) únicamente durante el horario de funcionamiento.',
  },
};

const MLY_LABELS: Record<string, string> = {
  no_parking: 'Prohibido estacionar ("E" tachada)',
  no_parking_time: 'Prohibido estacionar con placa horaria',
  no_stopping: 'Prohibido estacionar y detenerse (doble cruz)',
  ciclovia_remapped: 'Ciclovía CABA (señal verificada)',
  parking_info: 'Cartel informativo Estacionamiento',
  disabled_parking: 'Espacio reservado discapacidad',
};

const BUS_VERIF_META: Record<
  string,
  { label: string; badgeClass: 'ok' | 'info' | 'warn'; detail: string }
> = {
  mly_osm: {
    label: 'Corroborada Mapillary + OSM',
    badgeClass: 'ok',
    detail: 'GCBA (08/08/2019) confirmada por señal callejera en Mapillary y parada activa en OpenStreetMap posteriores.',
  },
  mly: {
    label: 'Corroborada Mapillary',
    badgeClass: 'ok',
    detail: 'GCBA (08/08/2019) confirmada por señal callejera de prohibido estacionar en Mapillary posterior.',
  },
  osm: {
    label: 'Corroborada OSM',
    badgeClass: 'info',
    detail: 'GCBA (08/08/2019) confirmada por parada actualizada en OpenStreetMap posterior a esa fecha.',
  },
  osm_mly: {
    label: 'OSM + Mapillary (nueva)',
    badgeClass: 'ok',
    detail: 'Parada mapeada en OpenStreetMap (no figuraba en GCBA 2019) y corroborada por señal callejera en Mapillary.',
  },
  osm_only: {
    label: 'Solo OpenStreetMap',
    badgeClass: 'info',
    detail: 'Parada mapeada en OpenStreetMap (no figuraba en el padrón GCBA del 08/08/2019).',
  },
  gcba_2019: {
    label: 'Solo GCBA ago-2019 (sin corroborar)',
    badgeClass: 'warn',
    detail: 'Figura únicamente en el padrón GCBA del 08/08/2019 sin corroboración posterior en Mapillary ni OSM.',
  },
};

function fmtRadiusShort(meters: number): string {
  return meters >= 1000
    ? `${(meters / 1000).toFixed(meters % 1000 === 0 ? 0 : 1)} km`
    : `${meters} m`;
}

function isHourInQuietWindow(hour: number, startHour: number, endHour: number): boolean {
  const h = Math.max(0, Math.min(23, Math.floor(hour)));
  const s = Math.max(0, Math.min(23, Math.floor(startHour)));
  const e = Math.max(0, Math.min(23, Math.floor(endHour)));
  if (s === e) return false;
  return s < e ? h >= s && h < e : h >= s || h < e;
}

let activeWebAlarmAudio: HTMLAudioElement | null = null;
let activeWebAlarmFadeTimer: number | null = null;
let activeWebAlarmStopTimer: number | null = null;

function stopActiveWebAlarmAudio(): void {
  if (activeWebAlarmFadeTimer !== null) {
    window.clearInterval(activeWebAlarmFadeTimer);
    activeWebAlarmFadeTimer = null;
  }
  if (activeWebAlarmStopTimer !== null) {
    window.clearTimeout(activeWebAlarmStopTimer);
    activeWebAlarmStopTimer = null;
  }
  if (activeWebAlarmAudio) {
    try {
      activeWebAlarmAudio.pause();
      activeWebAlarmAudio.currentTime = 0;
    } catch {
      // ignore pause errors
    }
    activeWebAlarmAudio = null;
  }
  if (typeof window !== 'undefined' && 'speechSynthesis' in window) {
    try {
      window.speechSynthesis.cancel();
    } catch {
      // ignore
    }
  }
}

function playReminderFeedback(opts: {
  soundEnabled: boolean;
  hapticEnabled: boolean;
  alarmTone?: AlarmTone;
  customAudioUrl?: string | null;
  alarmVolume?: number;
  fadeInSeconds?: number;
  vibrationPattern?: VibrationPattern;
  vibrationOnly?: boolean;
  nightQuietActive?: boolean;
  ttsEnabled?: boolean;
  ttsText?: string;
  ttsSpeechRate?: number;
  ttsVoiceName?: string;
  lang?: AppLang;
  isPreview?: boolean;
  onPlaybackEnded?: () => void;
}): void {
  const {
    soundEnabled,
    hapticEnabled,
    alarmTone = 'default',
    customAudioUrl = null,
    alarmVolume = 0.85,
    fadeInSeconds = 5,
    vibrationPattern = 'rapidPulses',
    vibrationOnly = false,
    nightQuietActive = false,
    ttsEnabled = false,
    ttsText,
    ttsSpeechRate = 1.0,
    ttsVoiceName,
    lang = 'es',
    isPreview = false,
    onPlaybackEnded,
  } = opts;

  const audioBlocked = vibrationOnly || nightQuietActive;
  const targetVol = Math.max(0.1, Math.min(1.0, alarmVolume));

  if (hapticEnabled && vibrationPattern !== 'off') {
    triggerWebVibration(vibrationPattern);
  }

  let customStarted = false;
  if (!audioBlocked && soundEnabled && customAudioUrl && typeof window !== 'undefined') {
    try {
      stopActiveWebAlarmAudio();
      const audio = new Audio(customAudioUrl);
      const effectiveFadeSec = isPreview ? Math.min(fadeInSeconds, 4) : fadeInSeconds;
      const startVol = effectiveFadeSec > 0 ? Math.min(targetVol, 0.08) : targetVol;
      audio.volume = startVol;
      activeWebAlarmAudio = audio;
      const finish = () => {
        if (activeWebAlarmAudio === audio) {
          stopActiveWebAlarmAudio();
        }
        onPlaybackEnded?.();
      };
      audio.onended = finish;
      audio.onerror = finish;
      const playPromise = audio.play();
      if (playPromise && typeof playPromise.catch === 'function') {
        playPromise.catch(() => {
          finish();
        });
      }
      if (effectiveFadeSec > 0) {
        const startedAt = Date.now();
        const fadeMs = effectiveFadeSec * 1000;
        activeWebAlarmFadeTimer = window.setInterval(() => {
          if (activeWebAlarmAudio !== audio) return;
          const progress = Math.min(1, Math.max(0, (Date.now() - startedAt) / fadeMs));
          audio.volume = Math.min(1, startVol + (targetVol - startVol) * progress);
          if (progress >= 1 && activeWebAlarmFadeTimer !== null) {
            window.clearInterval(activeWebAlarmFadeTimer);
            activeWebAlarmFadeTimer = null;
          }
        }, 150);
      }
      activeWebAlarmStopTimer = window.setTimeout(finish, isPreview ? 5000 : 12000);
      customStarted = true;
    } catch {
      customStarted = false;
    }
  }

  if (!audioBlocked && soundEnabled && !customStarted && typeof window !== 'undefined') {
    const freqHz =
      alarmTone === 'chime'
        ? 659.25
        : alarmTone === 'bell'
          ? 880
          : alarmTone === 'urgent'
            ? 1046.5
            : 784;
    const durationMs =
      alarmTone === 'chime'
        ? 520
        : alarmTone === 'bell'
          ? 460
          : alarmTone === 'urgent'
            ? 540
            : 380;
    playWebAlertTone({
      volume: targetVol,
      fadeInSeconds: fadeInSeconds > 0 ? Math.min(0.22, fadeInSeconds) : 0,
      frequencyHz: freqHz,
      durationMs,
    });
    window.setTimeout(() => {
      onPlaybackEnded?.();
    }, durationMs + 160);
  }

  if (!audioBlocked && ttsEnabled && ttsText) {
    speakWebTts({
      text: ttsText,
      langCode: lang,
      speechRate: Math.max(0.75, Math.min(1.4, ttsSpeechRate)),
      voiceName: ttsVoiceName || '',
    });
  }
}

function normalizeDiacritics(raw: string): string {
  return normalizeBaquiaSearchQuery(raw);
}

const HOLIDAY_MAP = buildHolidayMap((feriadosJson.holidays || []) as HolidayItem[]);
const BARRIOS_LIST = (barriosJson.barrios || []) as BarrioIndexItem[];
const BARRIOS_SEARCH_INDEX = BARRIOS_LIST.map((b) => ({
  item: b,
  norm: normalizeDiacritics(b.name),
}));

const GEOCODE_CACHE_KEY = 'baquia_geocode_cache_v1';
const GEOCODE_CACHE_TTL_MS = 14 * 24 * 3600_000;
const GEOCODE_CACHE_MAX = 50;

function readGeocodeCache(): Record<string, CachedGeocodeEntry> {
  try {
    const raw = window.localStorage.getItem(GEOCODE_CACHE_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw) as Record<string, CachedGeocodeEntry>;
    return parsed && typeof parsed === 'object' ? parsed : {};
  } catch {
    return {};
  }
}

function writeGeocodeCache(key: string, lng: number, lat: number): void {
  try {
    const map = readGeocodeCache();
    map[key] = { lng, lat, ts: Date.now() };
    const keys = Object.keys(map);
    if (keys.length > GEOCODE_CACHE_MAX) {
      keys
        .sort((a, b) => (map[a]?.ts || 0) - (map[b]?.ts || 0))
        .slice(0, keys.length - GEOCODE_CACHE_MAX)
        .forEach((k) => delete map[k]);
    }
    window.localStorage.setItem(GEOCODE_CACHE_KEY, JSON.stringify(map));
  } catch {
    // ignore
  }
}

export function App() {
  const [initialPrefs] = useState(() => loadPreferences());
  const initialMapViewRef = useRef<MapViewport>(initialPrefs.mapView ?? DEFAULT_CABA_VIEW);

  const [systemPrefersDark, setSystemPrefersDark] = useState<boolean>(() => {
    if (typeof window === 'undefined' || !window.matchMedia) return true;
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  });

  useEffect(() => {
    if (typeof window === 'undefined' || !window.matchMedia) return;
    const mq = window.matchMedia('(prefers-color-scheme: dark)');
    const onChange = (e: MediaQueryListEvent) => setSystemPrefersDark(e.matches);
    mq.addEventListener?.('change', onChange);
    return () => mq.removeEventListener?.('change', onChange);
  }, []);

  const buildSettingsFromPrefs = useCallback(
    (prefs: StoredPreferences): ParkingSettingsState => {
      const resolvedProfiles = resolveAlertProfiles(prefs.alertProfiles);
      const activeProf = prefs.alertProfile ?? 'medium';
      const activeProfCfg = resolvedProfiles[activeProf];
      return {
        themeMode:
          prefs.themeMode ??
          (typeof prefs.darkMode === 'boolean' ? (prefs.darkMode ? 'dark' : 'light') : 'system'),
        amoledBlack: prefs.amoledBlack ?? false,
        language: prefs.language ?? 'system',
        unitSystem: prefs.unitSystem ?? 'metric',
        keepScreenOnMode: prefs.keepScreenOnMode ?? 'never',
        autoDimSeconds: prefs.autoDimSeconds ?? 0,
        preferredNavApp: prefs.preferredNavApp ?? 'ask',
        ttsSpeechRate: prefs.ttsSpeechRate ?? 1.0,
        ttsVoiceName: prefs.ttsVoiceName,
        ttsAudioDucking: prefs.ttsAudioDucking ?? true,
        ttsAudioChannel: prefs.ttsAudioChannel ?? 'navigation',
        wifiOnlyHeavyDownloads: prefs.wifiOnlyHeavyDownloads ?? false,
        cacheMaxMb: prefs.cacheMaxMb ?? 150,
        nearbyEnabled: prefs.nearbyEnabled ?? false,
        nearbyRadiusMeters: prefs.nearbyRadiusMeters ?? 500,
        nearbyAnchor: prefs.nearbyAnchor ?? 'auto',
        visibleLayerChips: prefs.visibleLayerChips ?? [...ALL_LAYER_CHIP_KEYS],
        layerChipOrder: prefs.layerChipOrder ?? [...ALL_LAYER_CHIP_KEYS],
        uiScale: prefs.uiScale ?? 'normal',
        highContrast: prefs.highContrast ?? false,
        colorblindFriendly: prefs.colorblindFriendly ?? false,
        highlightSelectedElement: prefs.highlightSelectedElement ?? true,
        reducedMotion: prefs.reducedMotion ?? false,
        hapticAlerts: prefs.hapticAlerts ?? activeProfCfg.hapticAlerts,
        soundAlerts: prefs.soundAlerts ?? activeProfCfg.soundAlerts,
        alertProfile: activeProf,
        alertProfiles: resolvedProfiles,
        alarmTone: prefs.alarmTone ?? activeProfCfg.alarmTone,
        alarmToneUri: prefs.alarmToneUri,
        alarmToneLabel: prefs.alarmToneLabel,
        alarmVolume: prefs.alarmVolume ?? activeProfCfg.alarmVolume,
        fadeInSeconds: prefs.fadeInSeconds ?? activeProfCfg.fadeInSeconds,
        vibrationPattern: prefs.vibrationPattern ?? activeProfCfg.vibrationPattern,
        vibrationOnly: prefs.vibrationOnly ?? activeProfCfg.vibrationOnly,
        pauseMusicOnAlarm: prefs.pauseMusicOnAlarm ?? true,
        duringCallBehavior: prefs.duringCallBehavior ?? 'vibrateOnly',
        snoozeMinutes: prefs.snoozeMinutes ?? 10,
        nightQuietModeEnabled: prefs.nightQuietModeEnabled ?? false,
        nightQuietStartHour: prefs.nightQuietStartHour ?? 23,
        nightQuietEndHour: prefs.nightQuietEndHour ?? 7,
        ttsAlerts: prefs.ttsAlerts ?? activeProfCfg.ttsAlerts,
        confirmFinishSession: prefs.confirmFinishSession ?? true,
        stayHours: prefs.stayHours ?? 3,
        remEnabled: prefs.remEnabled ?? true,
        remLeadMin: prefs.remLeadMin ?? 30,
        escalatedReminders: prefs.escalatedReminders ?? false,
        secondaryLeadMin: prefs.secondaryLeadMin ?? 10,
        nightBeforeAlertEnabled: prefs.nightBeforeAlertEnabled ?? false,
        nightBeforeAlertHour: prefs.nightBeforeAlertHour ?? 21,
        btCarDisconnectReminder: prefs.btCarDisconnectReminder ?? false,
        btCarDeviceName: prefs.btCarDeviceName,
        promptParkingNotePhoto: prefs.promptParkingNotePhoto ?? false,
        autoOfferCalendarIcs: prefs.autoOfferCalendarIcs ?? false,
        vehicleProfile: prefs.vehicleProfile ?? 'car',
        applyVehicleProfileToMap: prefs.applyVehicleProfileToMap ?? true,
        preferFreeOverMetered: prefs.preferFreeOverMetered ?? false,
        avoidNightCrimeZones: prefs.avoidNightCrimeZones ?? false,
        weatherRainAlertEnabled: prefs.weatherRainAlertEnabled ?? true,
        weatherRainMinMm: prefs.weatherRainMinMm ?? 3,
        weatherWindAlertEnabled: prefs.weatherWindAlertEnabled ?? true,
        weatherWindMinKmh: prefs.weatherWindMinKmh ?? 45,
        blinkayBudgetAlertEnabled: prefs.blinkayBudgetAlertEnabled ?? false,
        blinkayMaxBudgetArs: prefs.blinkayMaxBudgetArs ?? 3000,
        residentMibaEnabled: prefs.residentMibaEnabled ?? false,
        residentMibaLat: prefs.residentMibaLat,
        residentMibaLng: prefs.residentMibaLng,
        residentMibaLabel: prefs.residentMibaLabel,
        coordinateFormat: prefs.coordinateFormat ?? 'decimal',
        mapOrientation: prefs.mapOrientation ?? 'northUp',
        saveSearchHistory: prefs.saveSearchHistory ?? true,
        offlineMode: prefs.offlineMode ?? false,
      };
    },
    [],
  );

  // Local device settings (100% parity with Flutter Android + Baquía Alarm / Radar)
  const [appSettings, setAppSettings] = useState<ParkingSettingsState>(() =>
    buildSettingsFromPrefs(initialPrefs),
  );
  const appSettingsRef = useRef(appSettings);
  appSettingsRef.current = appSettings;
  const customAudioUrlRef = useRef<string | null>(null);
  const [testAudioActive, setTestAudioActive] = useState<boolean>(false);

  useEffect(() => {
    return () => {
      stopActiveWebAlarmAudio();
      if (customAudioUrlRef.current) {
        URL.revokeObjectURL(customAudioUrlRef.current);
        customAudioUrlRef.current = null;
      }
    };
  }, []);

  const darkMode =
    appSettings.themeMode === 'dark' ||
    (appSettings.themeMode === 'system' && systemPrefersDark);
  const lang: AppLang = useMemo(
    () => resolveAppLang(appSettings.language),
    [appSettings.language],
  );
  const langRef = useRef<AppLang>(lang);
  langRef.current = lang;

  const [settingsOpen, setSettingsOpen] = useState<boolean>(false);
  const [quickGuideOpen, setQuickGuideOpen] = useState<boolean>(false);
  const [isAutoDimmed, setIsAutoDimmed] = useState<boolean>(false);
  const [cacheVersion, setCacheVersion] = useState<number>(0);
  const [parkedPhotoDataUrl, setParkedPhotoDataUrl] = useState<string | null>(() => {
    try {
      return typeof window !== 'undefined' ? window.localStorage.getItem('baquia_parked_photo_v1') : null;
    } catch {
      return null;
    }
  });
  const [legendOpen, setLegendOpen] = useState<boolean>(() =>
    typeof window !== 'undefined' ? window.innerWidth >= 768 : true,
  );
  const [isFullscreen, setIsFullscreen] = useState<boolean>(false);

  // Reference anchors for the nearby radius filter & Resident MiBA
  const [gpsCenter, setGpsCenter] = useState<{ lng: number; lat: number } | null>(null);
  const [activeRoute, setActiveRoute] = useState<ParkingRouteResult | null>(null);
  const [routeLoading, setRouteLoading] = useState<boolean>(false);
  const [searchAnchor, setSearchAnchor] = useState<{ lng: number; lat: number; label: string } | null>(null);
  const [mapCenter, setMapCenter] = useState<{ lng: number; lat: number }>(() => ({
    lng: initialMapViewRef.current.lng,
    lat: initialMapViewRef.current.lat,
  }));

  // Official ART Clock & Argentina Holidays (holidays bundled statically -> 0 boot fetch, 0 flash)
  const [clockStatus, setClockStatus] = useState<ClockStatus>(() => getClockStatus());
  const [liveNowMs, setLiveNowMs] = useState<number>(() => getOfficialNowMs());
  const [timeMode, setTimeMode] = useState<'live' | 'custom'>('live');
  const [customStartMs, setCustomStartMs] = useState<number>(() => getOfficialNowMs());
  const stayHours = appSettings.stayHours;
  const remEnabled = appSettings.remEnabled;
  const remLeadMin = appSettings.remLeadMin;

  // Map layers & interaction
  const [layers, setLayers] = useState<LayerVisibility>(DEFAULT_LAYERS);
  const [selected, setSelected] = useState<SelectedFeature>(null);
  const [reportPickMode, setReportPickMode] = useState<boolean>(false);
  const [reportDraft, setReportDraft] = useState<{
    lat: number;
    lng: number;
    street: string;
    altura: string;
    lado: 'I' | 'D' | '';
    barrio: string;
  } | null>(null);
  const [submittingReport, setSubmittingReport] = useState<boolean>(false);
  const [savingParking, setSavingParking] = useState<boolean>(false);
  const [parkHereDraft, setParkHereDraft] = useState<WebParkHereDraft | null>(null);
  const [editingSession, setEditingSession] = useState<ParkingSession | null>(null);
  const [legalDisclaimerAccepted, setLegalDisclaimerAccepted] = useState<boolean>(() => {
    try {
      return typeof window !== 'undefined' && window.localStorage.getItem('baquia_legal_disclaimer_accepted_v1') === '1';
    } catch {
      return false;
    }
  });
  const [legalDialogOpen, setLegalDialogOpen] = useState<boolean>(false);
  const acceptLegalDisclaimer = useCallback(() => {
    setLegalDisclaimerAccepted(true);
    try {
      window.localStorage.setItem('baquia_legal_disclaimer_accepted_v1', '1');
      window.localStorage.setItem('baquia_legal_disclaimer_version', 'v1');
      window.localStorage.setItem('baquia_legal_disclaimer_accepted_at_ms', String(Date.now()));
    } catch {
      // ignore
    }
  }, []);
  const [drawerCollapsed, setDrawerCollapsed] = useState<boolean>(() =>
    typeof window !== 'undefined' ? window.innerWidth <= 920 : false,
  );

  // Address / Barrio Search + local search history (up to 12 items)
  const [searchText, setSearchText] = useState<string>('');
  const [searching, setSearching] = useState<boolean>(false);
  const [searchHistory, setSearchHistory] = useState<SearchHistoryItem[]>(() => loadSearchHistory());
  const searchAbortRef = useRef<AbortController | null>(null);
  const lastNominatimAtRef = useRef<number>(0);
  const nominatimBackoffUntilRef = useRef<number>(0);

  // Lazy Firebase Auth + On-Demand Community Data
  const fbRef = useRef<FirebaseClientModule | null>(null);
  const authAttachedRef = useRef(false);
  const unsubAuthRef = useRef<(() => void) | null>(null);
  const [user, setUser] = useState<User | null>(null);
  const userRef = useRef<User | null>(null);
  userRef.current = user;
  const [authFallbackUrl, setAuthFallbackUrl] = useState<string | null>(null);
  const [mobileLoginOpen, setMobileLoginOpen] = useState<boolean>(() => {
    if (typeof window === 'undefined') return false;
    return new URLSearchParams(window.location.search).get('mobileLogin') === '1';
  });
  const [mobileLoginState] = useState<string | undefined>(() => {
    if (typeof window === 'undefined') return undefined;
    const raw = new URLSearchParams(window.location.search).get('state')?.trim() || '';
    return /^[A-Za-z0-9._-]{8,128}$/.test(raw) ? raw : undefined;
  });
  const [mobileLinkCode, setMobileLinkCode] = useState<string | null>(null);
  const [mobileLinkBusy, setMobileLinkBusy] = useState<boolean>(false);
  const mobileAutoRedirectedRef = useRef<boolean>(false);
  const buildMobileDeepLink = useCallback(
    (code: string) => {
      const base = `baquiaparking://auth?code=${encodeURIComponent(code)}`;
      return mobileLoginState ? `${base}&state=${encodeURIComponent(mobileLoginState)}` : base;
    },
    [mobileLoginState],
  );
  const [sessions, setSessions] = useState<ParkingSession[]>([]);
  const [reports, setReports] = useState<SignReport[]>([]);
  const [loadingReports, setLoadingReports] = useState<boolean>(false);
  const [votesByReport, setVotesByReport] = useState<Record<string, ReportVoteSummary>>({});
  const votesByReportRef = useRef<Record<string, ReportVoteSummary>>({});
  votesByReportRef.current = votesByReport;

  // Toasts & Timers
  const [toasts, setToasts] = useState<ToastItem[]>([]);
  const toastSeqRef = useRef(1);
  const mapHandleRef = useRef<ParkingMapHandle | null>(null);
  const reminderTimerRef = useRef<number | null>(null);
  const secondaryReminderTimerRef = useRef<number | null>(null);
  const firedReminderKeyRef = useRef<string>('');
  const firedSecondaryKeyRef = useRef<string>('');

  const pushToast = useCallback(
    (
      title: string,
      body: string,
      tone: ToastItem['tone'] = 'info',
      actionHref?: string,
      actionLabel?: string,
    ) => {
      const id = toastSeqRef.current++;
      setToasts((prev) => [...prev.slice(-2), { id, title, body, tone, actionHref, actionLabel }]);
      window.setTimeout(() => {
        setToasts((prev) => prev.filter((item) => item.id !== id));
      }, 6500);
    },
    [],
  );

  const updateAppSettings = useCallback(
    (
      patch: Partial<ParkingSettingsState> & {
        clearResidentMiba?: boolean;
        clearAlarmToneUri?: boolean;
        clearTtsVoiceName?: boolean;
      },
    ) => {
      const { clearResidentMiba, clearAlarmToneUri, clearTtsVoiceName, ...rest } = patch;
      if (clearAlarmToneUri && customAudioUrlRef.current) {
        URL.revokeObjectURL(customAudioUrlRef.current);
        customAudioUrlRef.current = null;
      }
      const effectiveApplyProfile =
        rest.applyVehicleProfileToMap ?? appSettingsRef.current.applyVehicleProfileToMap;
      const effectiveProfile = rest.vehicleProfile ?? appSettingsRef.current.vehicleProfile;
      if (effectiveApplyProfile && (effectiveProfile === 'moto' || effectiveProfile === 'utility')) {
        setLayers((prev) => (prev.cajones ? prev : { ...prev, cajones: true }));
      }
      setAppSettings((prev) => {
        const next: ParkingSettingsState = {
          ...prev,
          ...rest,
          ...(clearResidentMiba
            ? {
                residentMibaEnabled: false,
                residentMibaLat: undefined,
                residentMibaLng: undefined,
                residentMibaLabel: undefined,
              }
            : {}),
          ...(clearAlarmToneUri
            ? {
                alarmToneUri: undefined,
                alarmToneLabel: undefined,
              }
            : {}),
          ...(clearTtsVoiceName
            ? {
                ttsVoiceName: undefined,
              }
            : {}),
        };
        const darkPatch =
          rest.themeMode === 'dark'
            ? { darkMode: true }
            : rest.themeMode === 'light'
              ? { darkMode: false }
              : {};
        savePreferencesPatch({
          ...next,
          ...darkPatch,
          ...(clearAlarmToneUri ? { alarmToneUri: '', alarmToneLabel: '' } : {}),
          ...(clearTtsVoiceName ? { ttsVoiceName: '' } : {}),
        });
        return next;
      });
    },
    [],
  );

  const setStayHours = useCallback(
    (hours: number) => updateAppSettings({ stayHours: hours }),
    [updateAppSettings],
  );
  const setRemEnabled = useCallback(
    (enabled: boolean) => updateAppSettings({ remEnabled: enabled }),
    [updateAppSettings],
  );
  const setRemLeadMin = useCallback(
    (mins: number) => updateAppSettings({ remLeadMin: mins }),
    [updateAppSettings],
  );

  const handleImportPreferences = useCallback(
    (prefs: StoredPreferences, options?: { replace?: boolean }) => {
      setAppSettings((prev) => {
        if (options?.replace) {
          const existingMapView = loadPreferences().mapView;
          const nextStored: StoredPreferences = {
            ...(existingMapView ? { mapView: existingMapView } : {}),
            ...prefs,
          };
          const replaced = replaceAllPreferences(nextStored);
          return buildSettingsFromPrefs(replaced);
        }
        const merged: StoredPreferences = { ...prev, ...prefs };
        const next = buildSettingsFromPrefs(merged);
        savePreferencesPatch(merged);
        return next;
      });
    },
    [buildSettingsFromPrefs],
  );

  const handleResetDefaults = useCallback(() => {
    stopActiveWebAlarmAudio();
    setTestAudioActive(false);
    if (customAudioUrlRef.current) {
      URL.revokeObjectURL(customAudioUrlRef.current);
      customAudioUrlRef.current = null;
    }
    clearAllPreferences();
    setAppSettings(buildSettingsFromPrefs({}));
  }, [buildSettingsFromPrefs]);

  const handleClearSearchHistory = useCallback(() => {
    clearSearchHistory();
    setSearchHistory([]);
  }, []);

  const cacheSizeLabel = useMemo(() => {
    void cacheVersion;
    try {
      if (typeof window === 'undefined') return '0 KB';
      let bytes = 0;
      for (let i = 0; i < window.localStorage.length; i++) {
        const k = window.localStorage.key(i);
        if (!k) continue;
        if (k.startsWith('baquia_')) {
          bytes += (window.localStorage.getItem(k) || '').length * 2;
        }
      }
      if (bytes < 1024) return `${bytes} B`;
      if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
      return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
    } catch {
      return '—';
    }
  }, [cacheVersion]);

  const handleClearTempCache = useCallback(() => {
    try {
      window.localStorage.removeItem(GEOCODE_CACHE_KEY);
      fbRef.current?.clearSignReportsCache();
      fbRef.current?.clearVotesCache();
    } catch {
      // ignore storage errors
    }
    setCacheVersion((v) => v + 1);
  }, []);

  const handleSaveParkedPhoto = useCallback((file: File | null) => {
    if (!file) return;
    if (file.size > 4_000_000) {
      pushToast(
        tr(lang, { es: 'Foto demasiado grande', en: 'Photo too large', pt: 'Foto muito grande' }),
        tr(lang, {
          es: 'La foto supera los 4 MB. Elegí una imagen más liviana.',
          en: 'Photo exceeds 4 MB. Please pick a smaller image.',
          pt: 'A foto excede 4 MB. Escolha uma imagem menor.',
        }),
        'warn',
      );
      return;
    }
    const reader = new FileReader();
    reader.onload = () => {
      const result = typeof reader.result === 'string' ? reader.result : null;
      if (!result) return;
      setParkedPhotoDataUrl(result);
      try {
        window.localStorage.setItem('baquia_parked_photo_v1', result);
      } catch {
        pushToast(
          tr(lang, { es: 'Foto solo en memoria', en: 'Photo kept in memory', pt: 'Foto apenas na memória' }),
          tr(lang, {
            es: 'Foto guardada en memoria para esta sesión (almacenamiento del navegador lleno).',
            en: 'Photo kept in memory for this session (browser storage full).',
            pt: 'Foto mantida nesta sessão (armazenamento do navegador cheio).',
          }),
          'warn',
        );
      }
      setCacheVersion((v) => v + 1);
    };
    reader.readAsDataURL(file);
  }, [lang, pushToast]);

  const handleClearParkedPhoto = useCallback(() => {
    setParkedPhotoDataUrl(null);
    try {
      window.localStorage.removeItem('baquia_parked_photo_v1');
    } catch {
      // ignore
    }
    setCacheVersion((v) => v + 1);
  }, []);

  const recordSearchHistory = useCallback(
    (label: string, lat: number, lng: number, sub?: string) => {
      if (!appSettingsRef.current.saveSearchHistory) return;
      const updated = addSearchHistoryEntry({ label, lat, lng, sub });
      setSearchHistory(updated);
    },
    [],
  );

  const handleSetResidentMibaHere = useCallback(() => {
    const anchor = searchAnchor ?? (gpsCenter ? { ...gpsCenter, label: 'GPS' } : { ...mapCenter, label: 'CABA' });
    updateAppSettings({
      residentMibaEnabled: true,
      residentMibaLat: anchor.lat,
      residentMibaLng: anchor.lng,
      residentMibaLabel: anchor.label,
    });
    pushToast(
      t(langRef.current, 'residentMibaTitle'),
      t(langRef.current, 'residentMibaSaved', { label: anchor.label }),
      'ok',
    );
  }, [gpsCenter, mapCenter, pushToast, searchAnchor, updateAppSettings]);

  const handlePickWebAudioFile = useCallback(
    (file: File) => {
      if (customAudioUrlRef.current) {
        URL.revokeObjectURL(customAudioUrlRef.current);
      }
      const objectUrl = URL.createObjectURL(file);
      customAudioUrlRef.current = objectUrl;
      updateAppSettings({
        alarmToneUri: `web-audio://${file.name}`,
        alarmToneLabel: file.name,
      });
      pushToast(
        t(langRef.current, 'alarmToneTitle'),
        t(langRef.current, 'alarmTonePickedToast', { label: file.name }),
        'ok',
      );
    },
    [pushToast, updateAppSettings],
  );

  const handleStopTestAlarm = useCallback(() => {
    stopActiveWebAlarmAudio();
    setTestAudioActive(false);
  }, []);

  const handleTestAlarm = useCallback(() => {
    const s = appSettingsRef.current;
    const currentLang = langRef.current;
    const speech = t(currentLang, 'testAlarmSpeech', { mins: s.remLeadMin });
    const willPlaySound = s.soundAlerts && !s.vibrationOnly;
    setTestAudioActive(willPlaySound);
    playReminderFeedback({
      soundEnabled: s.soundAlerts,
      hapticEnabled: s.hapticAlerts,
      alarmTone: s.alarmTone,
      customAudioUrl: customAudioUrlRef.current,
      alarmVolume: s.alarmVolume,
      fadeInSeconds: s.fadeInSeconds,
      vibrationPattern: s.vibrationPattern,
      vibrationOnly: s.vibrationOnly,
      ttsEnabled: s.ttsAlerts,
      ttsText: speech,
      ttsSpeechRate: s.ttsSpeechRate,
      ttsVoiceName: s.ttsVoiceName,
      lang: currentLang,
      isPreview: true,
      onPlaybackEnded: () => setTestAudioActive(false),
    });
    const profileLabel =
      s.alertProfile === 'soft'
        ? t(currentLang, 'alertProfileSoft')
        : s.alertProfile === 'intense'
          ? t(currentLang, 'alertProfileIntense')
          : t(currentLang, 'alertProfileMedium');
    pushToast(
      t(currentLang, 'testAlarmBtn'),
      t(currentLang, 'testAlarmTriggered', { profile: profileLabel }),
      'ok',
    );
  }, [pushToast]);

  const handleToggleFullscreen = useCallback(() => {
    if (typeof document === 'undefined') return;
    if (document.fullscreenElement) {
      document.exitFullscreen?.().catch(() => {});
    } else {
      document.documentElement.requestFullscreen?.().catch(() => {});
    }
  }, []);

  useEffect(() => {
    const onFsChange = () => setIsFullscreen(Boolean(document.fullscreenElement));
    document.addEventListener('fullscreenchange', onFsChange);
    return () => document.removeEventListener('fullscreenchange', onFsChange);
  }, []);

  // OLED Auto-Dim timer (resets on pointer/touch/key interaction)
  useEffect(() => {
    const secs = appSettings.autoDimSeconds;
    if (!secs || secs <= 0) {
      setIsAutoDimmed(false);
      return;
    }
    let timerId: number | null = null;
    const arm = () => {
      setIsAutoDimmed(false);
      if (timerId !== null) window.clearTimeout(timerId);
      timerId = window.setTimeout(() => setIsAutoDimmed(true), secs * 1000);
    };
    arm();
    window.addEventListener('pointerdown', arm, { passive: true });
    window.addEventListener('keydown', arm);
    window.addEventListener('wheel', arm, { passive: true });
    return () => {
      if (timerId !== null) window.clearTimeout(timerId);
      window.removeEventListener('pointerdown', arm);
      window.removeEventListener('keydown', arm);
      window.removeEventListener('wheel', arm);
    };
  }, [appSettings.autoDimSeconds]);

  // Smart Screen Wake Lock (when browser supports navigator.wakeLock)
  useEffect(() => {
    const mode = appSettings.keepScreenOnMode;
    const hasActiveSession = sessions.some((s) => s.active);
    const shouldHold =
      mode === 'always' ||
      (mode === 'activeSession' && hasActiveSession) ||
      mode === 'charging';
    if (!shouldHold || typeof navigator === 'undefined') return;
    const wakeLockApi = (
      navigator as unknown as {
        wakeLock?: { request: (type: 'screen') => Promise<{ release: () => Promise<void> }> };
      }
    ).wakeLock;
    if (!wakeLockApi) return;

    let sentinel: { release: () => Promise<void> } | null = null;
    let cancelled = false;
    const acquire = () => {
      if (document.visibilityState !== 'visible') return;
      wakeLockApi
        .request('screen')
        .then((s) => {
          if (cancelled) s.release().catch(() => {});
          else sentinel = s;
        })
        .catch(() => {});
    };
    acquire();
    const onVis = () => {
      if (document.visibilityState === 'visible') acquire();
    };
    document.addEventListener('visibilitychange', onVis);
    return () => {
      cancelled = true;
      document.removeEventListener('visibilitychange', onVis);
      sentinel?.release().catch(() => {});
    };
  }, [appSettings.keepScreenOnMode, sessions]);

  // Apply dark mode, AMOLED pure black, language, and accessibility attributes on <html>
  useEffect(() => {
    const root = document.documentElement;
    root.classList.toggle('dark', darkMode);
    if (darkMode && appSettings.amoledBlack) root.setAttribute('data-amoled', 'true');
    else root.removeAttribute('data-amoled');
  }, [darkMode, appSettings.amoledBlack]);

  useEffect(() => {
    const root = document.documentElement;
    root.lang = lang;
    if (appSettings.uiScale === 'normal') root.removeAttribute('data-ui-scale');
    else root.setAttribute('data-ui-scale', appSettings.uiScale);
    if (appSettings.highContrast) root.setAttribute('data-contrast', 'high');
    else root.removeAttribute('data-contrast');
    if (appSettings.reducedMotion) root.setAttribute('data-motion', 'reduced');
    else root.removeAttribute('data-motion');
  }, [lang, appSettings.uiScale, appSettings.highContrast, appSettings.reducedMotion]);

  // Never keep report pick mode or draft modal active after signing out
  useEffect(() => {
    if (!user) {
      setReportPickMode(false);
      setReportDraft(null);
    }
  }, [user]);

  // Sync official server time on mount, throttle resync on visibilitychange (30m); skipped in offlineMode
  useEffect(() => {
    let mounted = true;

    const doSync = async (forceInitial: boolean) => {
      if (appSettingsRef.current.offlineMode) return;
      const st = forceInitial
        ? await syncOfficialClock()
        : await syncOfficialClockIfStale(30 * 60_000);
      if (!mounted) return;
      setClockStatus(st);
      setLiveNowMs(getOfficialNowMs());
    };

    doSync(true);

    const onVis = () => {
      if (document.visibilityState === 'visible') {
        setLiveNowMs(getOfficialNowMs());
        doSync(false);
      }
    };
    document.addEventListener('visibilitychange', onVis);

    return () => {
      mounted = false;
      document.removeEventListener('visibilitychange', onVis);
    };
  }, []);

  // Minute-aligned live clock ticker (paused in 'custom' mode and when tab is hidden)
  useEffect(() => {
    if (timeMode !== 'live') return;
    let timerId: number | null = null;

    const scheduleNextMinute = () => {
      if (document.hidden) return;
      const now = getOfficialNowMs();
      const delay = Math.max(1000, 60_000 - (now % 60_000) + 150);
      timerId = window.setTimeout(() => {
        if (!document.hidden) {
          setLiveNowMs(getOfficialNowMs());
          scheduleNextMinute();
        }
      }, delay);
    };

    const stopTick = () => {
      if (timerId !== null) {
        window.clearTimeout(timerId);
        timerId = null;
      }
    };

    if (!document.hidden) scheduleNextMinute();

    const onVis = () => {
      stopTick();
      if (document.visibilityState === 'visible') {
        setLiveNowMs(getOfficialNowMs());
        scheduleNextMinute();
      }
    };
    document.addEventListener('visibilitychange', onVis);

    return () => {
      document.removeEventListener('visibilitychange', onVis);
      stopTick();
    };
  }, [timeMode]);

  // Lazy Firebase Auth attachment (only downloads vendor-firebase if returning signed-in user or user triggers auth)
  const attachFirebaseAuth = useCallback((fb: FirebaseClientModule) => {
    fbRef.current = fb;
    if (authAttachedRef.current) return;
    authAttachedRef.current = true;
    unsubAuthRef.current = fb.subscribeAuth((u) => {
      setUser(u);
      markAuthHint(Boolean(u));
      if (u) {
        setAuthFallbackUrl(null);
        fb.fetchUserSessionsOnce(u.uid)
          .then((items) => {
            if (fb.auth.currentUser?.uid === u.uid) {
              setSessions(items);
            }
          })
          .catch((err) => {
            console.error(err);
          });
      } else {
        setSessions([]);
        setReports([]);
        setVotesByReport({});
        setSelected((cur) => (cur?.type === 'report' ? null : cur));
        setLayers((prev) => (prev.community ? { ...prev, community: false } : prev));
        fb.clearSessionsCache();
        fb.clearVotesCache();
        fb.clearSignReportsCache();
      }
    });
  }, []);

  const ensureFirebaseReady = useCallback(async (): Promise<FirebaseClientModule> => {
    const fb = fbRef.current ?? (await loadFirebaseClient());
    attachFirebaseAuth(fb);
    return fb;
  }, [attachFirebaseAuth]);

  useEffect(() => {
    let active = true;
    let idleId: number | null = null;
    let timeoutId: number | null = null;

    const rehydrate = () => {
      if (mobileLoginOpen) {
        loadFirebaseClient().then((fb) => {
          if (active) attachFirebaseAuth(fb);
        });
        return;
      }
      hasPriorFirebaseSession().then((hasPrior) => {
        if (!active || !hasPrior) return;
        loadFirebaseClient().then((fb) => {
          if (active) attachFirebaseAuth(fb);
        });
      });
    };

    const win = typeof window !== 'undefined' ? window : undefined;
    if (mobileLoginOpen) {
      rehydrate();
    } else if (win && typeof win.requestIdleCallback === 'function') {
      idleId = win.requestIdleCallback(rehydrate, { timeout: 1200 });
    } else if (win) {
      timeoutId = globalThis.setTimeout(rehydrate, 150) as unknown as number;
    }

    return () => {
      active = false;
      if (idleId !== null && win && typeof win.cancelIdleCallback === 'function') {
        win.cancelIdleCallback(idleId);
      }
      if (timeoutId !== null) globalThis.clearTimeout(timeoutId);
      searchAbortRef.current?.abort();
      unsubAuthRef.current?.();
      unsubAuthRef.current = null;
      authAttachedRef.current = false;
    };
  }, [attachFirebaseAuth, mobileLoginOpen]);

  useEffect(() => {
    if (
      !mobileLoginOpen ||
      !user ||
      user.isAnonymous ||
      mobileLinkCode ||
      mobileAutoRedirectedRef.current
    ) {
      return;
    }
    mobileAutoRedirectedRef.current = true;
    setMobileLinkBusy(true);
    void ensureFirebaseReady()
      .then((fb) => fb.requestMobileLinkCode(mobileLoginState))
      .then((res) => {
        setMobileLinkCode(res.code);
        if (typeof window !== 'undefined') {
          window.location.href = buildMobileDeepLink(res.code);
        }
      })
      .catch(() => {
        // Leave mobileAutoRedirectedRef=true to prevent infinite retry loops;
        // user can tap the manual link button to retry.
      })
      .finally(() => {
        setMobileLinkBusy(false);
      });
  }, [buildMobileDeepLink, ensureFirebaseReady, mobileLinkCode, mobileLoginOpen, mobileLoginState, user]);

  const loadCommunityReports = useCallback(
    async (force = false) => {
      const fb = fbRef.current;
      if (!fb || !fb.auth.currentUser) return;
      setLoadingReports(true);
      try {
        const res = await fb.fetchPublicSignReports({ force });
        setReports(res.items);
        if (force) {
          const curLang = langRef.current;
          pushToast(
            tr(curLang, {
              es: 'Reportes actualizados',
              en: 'Reports updated',
              pt: 'Relatos atualizados',
            }),
            tr(curLang, {
              es: `${res.items.length} reporte${res.items.length === 1 ? '' : 's'} de la comunidad cargados.`,
              en: `${res.items.length} community report${res.items.length === 1 ? '' : 's'} loaded.`,
              pt: `${res.items.length} relato${res.items.length === 1 ? '' : 's'} da comunidade carregados.`,
            }),
            'info',
          );
        }
      } catch (err) {
        console.error(err);
        const curLang = langRef.current;
        pushToast(
          tr(curLang, {
            es: 'No se pudieron cargar los reportes',
            en: 'Could not load reports',
            pt: 'Não foi possível carregar os relatos',
          }),
          tr(curLang, {
            es: 'Revisá tu conexión e intentá nuevamente.',
            en: 'Check your connection and try again.',
            pt: 'Verifique sua conexão e tente novamente.',
          }),
          'warn',
        );
      } finally {
        setLoadingReports(false);
      }
    },
    [pushToast],
  );

  // Load community reports only when the user explicitly turns the Comunidad layer ON
  useEffect(() => {
    if (!user || !layers.community) return;
    loadCommunityReports(false);
  }, [user, layers.community, loadCommunityReports]);

  const loadReportVotes = useCallback(async (reportId: string, uid: string, force = false) => {
    const fb = fbRef.current;
    if (!fb) return;
    const existing = votesByReportRef.current[reportId];
    if (existing?.loading) return;
    if (!force && existing && Date.now() - existing.loadedAtMs < 15 * 60_000) {
      return;
    }

    if (!force) {
      const cached = fb.getCachedVoteSummary(reportId, uid);
      if (cached) {
        setVotesByReport((prev) => ({
          ...prev,
          [reportId]: {
            confirm: cached.confirm,
            gone: cached.gone,
            mine: cached.mine,
            loading: false,
            loadedAtMs: cached.loadedAtMs,
          },
        }));
        return;
      }
    }

    setVotesByReport((prev) => ({
      ...prev,
      [reportId]: {
        confirm: prev[reportId]?.confirm ?? 0,
        gone: prev[reportId]?.gone ?? 0,
        mine: prev[reportId]?.mine,
        loading: true,
        loadedAtMs: prev[reportId]?.loadedAtMs ?? 0,
      },
    }));
    try {
      const list = await fb.fetchVotesForReport(reportId);
      let confirm = 0;
      let gone = 0;
      let mine: 'confirm' | 'gone' | undefined;
      for (const v of list) {
        if (v.vote === 'confirm') confirm += 1;
        else gone += 1;
        if (v.ownerId === uid) mine = v.vote;
      }
      const loadedAtMs = Date.now();
      fb.saveCachedVoteSummary(reportId, { confirm, gone, mine, uid, loadedAtMs });
      setVotesByReport((prev) => ({
        ...prev,
        [reportId]: { confirm, gone, mine, loading: false, loadedAtMs },
      }));
    } catch (err) {
      console.error(err);
      setVotesByReport((prev) => ({
        ...prev,
        [reportId]: {
          confirm: prev[reportId]?.confirm ?? 0,
          gone: prev[reportId]?.gone ?? 0,
          mine: prev[reportId]?.mine,
          loading: false,
          loadedAtMs: prev[reportId]?.loadedAtMs ?? 0,
        },
      }));
    }
  }, []);

  // Load votes ONLY for the single community report the user taps
  const selectedReportId = selected?.type === 'report' ? selected.report.id : null;
  useEffect(() => {
    if (!user || !selectedReportId) return;
    loadReportVotes(selectedReportId, user.uid, false);
  }, [user, selectedReportId, loadReportVotes]);

  const activeStartMs = timeMode === 'live' ? liveNowMs : customStartMs;
  const evalStartMs = Math.floor(activeStartMs / 60_000) * 60_000;

  const aveWindow = useMemo(
    () => evalRegimeWindow('ave', evalStartMs, stayHours, HOLIDAY_MAP),
    [evalStartMs, stayHours],
  );
  const medWindow = useMemo(
    () => evalRegimeWindow('med', evalStartMs, stayHours, HOLIDAY_MAP),
    [evalStartMs, stayHours],
  );
  const cajWindow = useMemo(
    () => evalRegimeWindow('caj', evalStartMs, stayHours, HOLIDAY_MAP),
    [evalStartMs, stayHours],
  );
  const centroWindow = useMemo(
    () => evalRegimeWindow('centro', evalStartMs, stayHours, HOLIDAY_MAP),
    [evalStartMs, stayHours],
  );
  const schoolWindow = useMemo(
    () => evalRegimeWindow('school', evalStartMs, stayHours, HOLIDAY_MAP),
    [evalStartMs, stayHours],
  );
  const bancoWindow = useMemo(
    () => evalRegimeWindow('banco', evalStartMs, stayHours, HOLIDAY_MAP),
    [evalStartMs, stayHours],
  );
  const embajadaWindow = useMemo(
    () => evalRegimeWindow('embajada', evalStartMs, stayHours, HOLIDAY_MAP),
    [evalStartMs, stayHours],
  );
  const feriaDowStates = useMemo(
    () => computeFeriaDowStates(evalStartMs, stayHours),
    [evalStartMs, stayHours],
  );
  const blinkayCost = useMemo(() => calcBlinkayCost(medWindow.activeMins), [medWindow.activeMins]);

  const activeSession = useMemo(() => sessions.find((s) => s.active) || null, [sessions]);

  // Schedule local relative-delay reminder timer (+ optional escalated secondary reminder) & missed-alert recovery
  useEffect(() => {
    if (reminderTimerRef.current !== null) {
      window.clearTimeout(reminderTimerRef.current);
      reminderTimerRef.current = null;
    }
    if (secondaryReminderTimerRef.current !== null) {
      window.clearTimeout(secondaryReminderTimerRef.current);
      secondaryReminderTimerRef.current = null;
    }
    if (!activeSession || !activeSession.reminderEnabled) return;

    const initialTarget = computeSessionAlarmTarget(activeSession, getOfficialNowMs());
    if (!initialTarget) return;

    const targetEventMs = initialTarget.eventAtMs;
    const triggerMs = initialTarget.triggerAtMs;
    const alertKey = `${activeSession.id}:${targetEventMs}:${triggerMs}:${activeSession.alarmMode || 'auto'}`;

    const fireAlert = (isSecondary = false) => {
      const key = isSecondary
        ? `${activeSession.id}:${targetEventMs}:sec:${appSettingsRef.current.secondaryLeadMin}`
        : alertKey;
      if (isSecondary) {
        if (firedSecondaryKeyRef.current === key) return;
        firedSecondaryKeyRef.current = key;
      } else {
        if (firedReminderKeyRef.current === key) return;
        firedReminderKeyRef.current = key;
      }
      const isMed = activeSession.rule === 5 || activeSession.rule === 6;
      const nowMs = getOfficialNowMs();
      const minsLeft = Math.max(0, Math.round((targetEventMs - nowMs) / 60_000));
      const curLang = langRef.current;
      let title: string;
      if (initialTarget.isCustomTime) {
        title = tr(curLang, {
          es: `🔔 Alarma de estacionamiento (${fmtArtHM(triggerMs)})`,
          en: `🔔 Parking alarm (${fmtArtHM(triggerMs)})`,
          pt: `🔔 Alarme de estacionamento (${fmtArtHM(triggerMs)})`,
        });
      } else if (!initialTarget.isRuleChange) {
        title =
          minsLeft <= 1
            ? tr(curLang, {
                es: '🔔 ¡Finalizó tu estadía estimada!',
                en: '🔔 Your estimated stay has ended!',
                pt: '🔔 Sua estadia estimada terminou!',
              })
            : tr(curLang, {
                es: `🔔 Tu estadía finaliza en ${minsLeft} min`,
                en: `🔔 Your stay ends in ${minsLeft} min`,
                pt: `🔔 Sua estadia termina em ${minsLeft} min`,
              });
      } else {
        title =
          minsLeft <= 1
            ? isMed
              ? tr(curLang, {
                  es: '🔔 ¡Arrancó el horario Blinkay!',
                  en: '🔔 Blinkay metered hours started!',
                  pt: '🔔 Começou o horário Blinkay!',
                })
              : tr(curLang, {
                  es: '🔔 ¡Pasó a PROHIBIDO ESTACIONAR!',
                  en: '🔔 NO PARKING is now active!',
                  pt: '🔔 Agora é PROIBIDO ESTACIONAR!',
                })
            : isMed
              ? tr(curLang, {
                  es: `🔔 En ${minsLeft} min arranca Blinkay`,
                  en: `🔔 Blinkay starts in ${minsLeft} min`,
                  pt: `🔔 Blinkay começa em ${minsLeft} min`,
                })
              : tr(curLang, {
                  es: `🔔 En ${minsLeft} min pasa a PROHIBIDO`,
                  en: `🔔 No Parking starts in ${minsLeft} min`,
                  pt: `🔔 Proibido estacionar em ${minsLeft} min`,
                });
      }
      const body = `${activeSession.street} ${activeSession.altura} (${fmtArtShort(targetEventMs, nowMs)}).`;
      const s = appSettingsRef.current;
      const nowHour = toArtParts(nowMs).hour;
      const nightQuietActive =
        s.nightQuietModeEnabled &&
        isHourInQuietWindow(nowHour, s.nightQuietStartHour, s.nightQuietEndHour);
      playReminderFeedback({
        soundEnabled: s.soundAlerts,
        hapticEnabled: s.hapticAlerts,
        alarmTone: s.alarmTone,
        customAudioUrl: customAudioUrlRef.current,
        alarmVolume: s.alarmVolume,
        fadeInSeconds: s.fadeInSeconds,
        vibrationPattern: s.vibrationPattern,
        vibrationOnly: s.vibrationOnly,
        nightQuietActive,
        ttsEnabled: s.ttsAlerts,
        ttsText: `${title.replace('🔔 ', '')}. ${activeSession.street} ${activeSession.altura}.`,
        ttsSpeechRate: s.ttsSpeechRate,
        ttsVoiceName: s.ttsVoiceName,
        lang: curLang,
      });
      pushToast(
        title,
        body,
        initialTarget.isRuleChange && !isMed ? 'danger' : 'warn',
        isMed ? 'https://webapp.blinkay.app/' : undefined,
        isMed ? t(curLang, 'openBlinkay') : undefined,
      );
      if ('Notification' in window && Notification.permission === 'granted') {
        new Notification(title, { body, icon: '/icon.svg' });
      }
    };

    const scheduleOrRecover = () => {
      const nowOfficial = getOfficialNowMs();
      const delayMs = triggerMs - nowOfficial;
      if (delayMs <= 0) {
        if (nowOfficial <= targetEventMs + 20 * 60_000) {
          fireAlert(false);
        }
      } else if (delayMs <= 24 * 3600_000) {
        if (reminderTimerRef.current !== null) window.clearTimeout(reminderTimerRef.current);
        reminderTimerRef.current = window.setTimeout(() => fireAlert(false), delayMs);
      }

      const s = appSettingsRef.current;
      if (
        !initialTarget.isCustomTime &&
        s.escalatedReminders &&
        s.secondaryLeadMin > 0 &&
        s.secondaryLeadMin < activeSession.reminderLeadMin
      ) {
        const secTriggerMs = targetEventMs - s.secondaryLeadMin * 60_000;
        const secDelayMs = secTriggerMs - nowOfficial;
        if (secDelayMs > 0 && secDelayMs <= 24 * 3600_000) {
          if (secondaryReminderTimerRef.current !== null) window.clearTimeout(secondaryReminderTimerRef.current);
          secondaryReminderTimerRef.current = window.setTimeout(() => fireAlert(true), secDelayMs);
        }
      }
    };

    scheduleOrRecover();
    const onVis = () => {
      if (document.visibilityState === 'visible') scheduleOrRecover();
    };
    document.addEventListener('visibilitychange', onVis);

    return () => {
      document.removeEventListener('visibilitychange', onVis);
      if (reminderTimerRef.current !== null) window.clearTimeout(reminderTimerRef.current);
      if (secondaryReminderTimerRef.current !== null) window.clearTimeout(secondaryReminderTimerRef.current);
    };
  }, [activeSession, appSettings.escalatedReminders, appSettings.secondaryLeadMin, pushToast]);

  // Helper: ensure signed in (lazy-loads Firebase SDK + triggers Google Sign-In on first save/report/vote/community)
  const ensureSignedIn = useCallback(async (): Promise<{ user: User; fb: FirebaseClientModule } | null> => {
    const fb = await ensureFirebaseReady();
    if (fb.auth.currentUser) return { user: fb.auth.currentUser, fb };
    const res = await fb.signInWithGoogle();
    if (res.user) return { user: res.user, fb };
    if (res.needsExternalBrowser) {
      setAuthFallbackUrl(fb.getStandaloneAuthUrl());
      const curLang = langRef.current;
      pushToast(
        tr(curLang, {
          es: 'Inicio de sesión requerido',
          en: 'Sign-in required',
          pt: 'Login necessário',
        }),
        tr(curLang, {
          es: 'Si tu navegador bloqueó la ventana de Google, abrí la app en una pestaña nueva para iniciar sesión.',
          en: 'If your browser blocked the Google popup, open the app in a new tab to sign in.',
          pt: 'Se o navegador bloqueou a janela do Google, abra o app em uma nova aba para entrar.',
        }),
        'warn',
      );
    }
    return null;
  }, [ensureFirebaseReady, pushToast]);

  const handleBackupToCloud = useCallback(async () => {
    const curLang = langRef.current;
    const authCtx = await ensureSignedIn();
    if (!authCtx) return;
    try {
      const json = exportPreferencesJson(appSettingsRef.current, { compact: true });
      await authCtx.fb.savePreferencesBackupToCloud(json);
      pushToast(t(curLang, 'cloudBackupTitle'), t(curLang, 'cloudBackupSavedToast'), 'ok');
    } catch {
      pushToast(
        t(curLang, 'cloudBackupTitle'),
        tr(curLang, {
          es: 'No se pudo guardar el respaldo en la nube. Intentá nuevamente.',
          en: 'Could not save cloud backup. Please try again.',
          pt: 'Não foi possível salvar o backup na nuvem. Tente novamente.',
        }),
        'danger',
      );
    }
  }, [ensureSignedIn, pushToast]);

  const handleRestoreFromCloud = useCallback(async () => {
    const curLang = langRef.current;
    const authCtx = await ensureSignedIn();
    if (!authCtx) return;
    try {
      const backup = await authCtx.fb.loadPreferencesBackupFromCloud();
      if (!backup?.preferencesJson) {
        pushToast(t(curLang, 'cloudBackupTitle'), t(curLang, 'cloudBackupEmptyToast'), 'info');
        return;
      }
      const envelope = parseImportedPreferencesEnvelope(backup.preferencesJson);
      handleImportPreferences(envelope.preferences, { replace: envelope.isFullParkingBackup });
      pushToast(t(curLang, 'cloudBackupTitle'), t(curLang, 'cloudBackupRestoredToast'), 'ok');
    } catch {
      pushToast(
        t(curLang, 'cloudBackupTitle'),
        tr(curLang, {
          es: 'No se pudo restaurar el respaldo desde la nube.',
          en: 'Could not restore backup from cloud.',
          pt: 'Não foi possível restaurar o backup da nuvem.',
        }),
        'danger',
      );
    }
  }, [ensureSignedIn, handleImportPreferences, pushToast]);

  const handleManualSignIn = async () => {
    const fb = await ensureFirebaseReady();
    const res = await fb.signInWithGoogle();
    const curLang = langRef.current;
    if (res.user) {
      const name =
        res.user.displayName?.split(' ')[0] ||
        tr(curLang, { es: 'Conductor', en: 'Driver', pt: 'Motorista' });
      pushToast(
        tr(curLang, { es: 'Sesión iniciada', en: 'Signed in', pt: 'Sessão iniciada' }),
        tr(curLang, { es: `Hola, ${name}.`, en: `Hi, ${name}.`, pt: `Olá, ${name}.` }),
        'ok',
      );
    } else if (res.needsExternalBrowser) {
      setAuthFallbackUrl(fb.getStandaloneAuthUrl());
    }
  };

  const handleCopyBlinkay = useCallback(
    (addr: string, rawLabel: string) => {
      const curLang = langRef.current;
      const done = () => {
        pushToast(
          tr(curLang, {
            es: '📋 Dirección copiada para Blinkay',
            en: '📋 Address copied for Blinkay',
            pt: '📋 Endereço copiado para o Blinkay',
          }),
          tr(curLang, {
            es: `${addr} (${rawLabel}). Verificá el tramo en Blinkay antes de confirmar.`,
            en: `${addr} (${rawLabel}). Confirm the exact block inside Blinkay before paying.`,
            pt: `${addr} (${rawLabel}). Confirme o trecho no Blinkay antes de finalizar.`,
          }),
          'ok',
          'https://webapp.blinkay.app/',
          t(curLang, 'openBlinkay'),
        );
      };
      if (navigator.clipboard?.writeText) {
        navigator.clipboard.writeText(addr).then(done).catch(done);
      } else {
        done();
      }
    },
    [pushToast],
  );

  const handleCopiedField = useCallback(
    (label: string, value: string) => {
      pushToast(t(langRef.current, 'copiedToast', { label, value }), value, 'ok');
    },
    [pushToast],
  );

  // Open "Guardar dónde estacioné" modal (parity with Android ParkHereSheet)
  const handleParkHere = (vereda: {
    props: {
      calle: string;
      alt: string;
      lado: 'I' | 'D' | '';
      barrio: string;
      rule: RuleCode;
      tar: '' | 'simple' | 'progresiva';
      conv?: number;
      bus?: number;
      caj?: number;
      mcnf?: number;
    };
    lngLat: [number, number];
    contextAlerts?: string[];
  }) => {
    setEditingSession(null);
    setParkHereDraft({
      lat: vereda.lngLat[1],
      lng: vereda.lngLat[0],
      street: vereda.props.calle,
      altura: vereda.props.alt,
      lado: vereda.props.lado,
      barrio: vereda.props.barrio,
      rule: vereda.props.rule,
      tarifa: vereda.props.tar,
      conv: vereda.props.conv,
      contextAlerts: vereda.contextAlerts,
      hasBusStop: (vereda.props.bus ?? 0) > 0,
      hasCajon: (vereda.props.caj ?? 0) > 0,
      hasMapillaryConflict: vereda.props.mcnf === 2,
    });
  };

  const handleEditActiveSession = () => {
    if (!activeSession) return;
    setEditingSession(activeSession);
    setParkHereDraft({
      lat: activeSession.lat,
      lng: activeSession.lng,
      street: activeSession.street,
      altura: activeSession.altura,
      lado: activeSession.lado,
      barrio: activeSession.barrio,
      rule: activeSession.rule,
      tarifa: activeSession.tarifa,
      conv: 0,
    });
  };

  // Save or update "Dónde estacioné" in Firestore (with deferred Google Sign-In)
  const handleConfirmParkHere = async (data: WebParkHereSubmitData) => {
    if (!parkHereDraft) return;
    const editing = editingSession;
    setSavingParking(true);
    const curLang = langRef.current;
    try {
      const authCtx = await ensureSignedIn();
      if (!authCtx) return;

      if (data.reminderEnabled && 'Notification' in window && Notification.permission === 'default') {
        Notification.requestPermission().catch(() => {});
      }

      const blinkayAddr =
        parkHereDraft.rule === 5 || parkHereDraft.rule === 6
          ? editing?.blinkayAddress || normalizeStreetForBlinkay(parkHereDraft.street, parkHereDraft.altura)
          : '';

      const existingIds = sessions.map((s) => s.id);
      const created = await authCtx.fb.saveParkingSession(
        {
          lat: parkHereDraft.lat,
          lng: parkHereDraft.lng,
          street: data.street,
          altura: data.altura,
          lado: parkHereDraft.lado,
          barrio: parkHereDraft.barrio,
          rule: parkHereDraft.rule,
          tarifa: parkHereDraft.tarifa,
          blinkayAddress: blinkayAddr,
          parkedAtMs: editing ? editing.parkedAtMs : activeStartMs,
          stayHours: data.stayHours,
          reminderEnabled: data.reminderEnabled,
          reminderLeadMin: data.reminderLeadMin,
          nextChangeMs: data.nextChangeMs,
          note: data.note,
          plannedEndMs: data.plannedEndMs,
          alarmMode: data.alarmMode,
          customAlarmAtMs: data.customAlarmAtMs,
        },
        existingIds,
      );
      setSessions([created]);
      setStayHours(Math.max(1, Math.min(24, Math.round(data.stayHours))));
      setRemEnabled(data.reminderEnabled);
      setRemLeadMin(data.reminderLeadMin);
      setParkHereDraft(null);
      setEditingSession(null);

      const computedTarget = computeSessionAlarmTarget(created, liveNowMs);
      if (!editing && appSettingsRef.current.autoOfferCalendarIcs && computedTarget) {
        downloadParkingReminderIcs({
          street: created.street,
          altura: created.altura,
          barrio: created.barrio,
          targetMs: computedTarget.isCustomTime ? computedTarget.triggerAtMs : computedTarget.eventAtMs,
          leadMin: created.reminderLeadMin,
          isMetered: created.rule === 5 || created.rule === 6,
          blinkayAddress: blinkayAddr,
          eventKind: computedTarget.isCustomTime
            ? 'custom_time'
            : computedTarget.isRuleChange
              ? 'rule_change'
              : 'stay_end',
        });
      }

      pushToast(
        editing
          ? t(curLang, 'editParkHereTitle')
          : tr(curLang, {
              es: '🚗 Ubicación guardada',
              en: '🚗 Parked location saved',
              pt: '🚗 Local salvo',
            }),
        `${created.street} ${created.altura}${
          computedTarget
            ? tr(curLang, {
                es: ` · Alarma ${fmtArtShort(computedTarget.triggerAtMs, liveNowMs)}.`,
                en: ` · Alarm ${fmtArtShort(computedTarget.triggerAtMs, liveNowMs)}.`,
                pt: ` · Alarme ${fmtArtShort(computedTarget.triggerAtMs, liveNowMs)}.`,
              })
            : editing && !created.reminderEnabled
              ? ` · ${t(curLang, 'alarmDisabledToast')}`
              : '.'
        }`,
        'ok',
      );
    } catch {
      pushToast(
        tr(curLang, { es: 'No se pudo guardar', en: 'Could not save', pt: 'Não foi possível salvar' }),
        tr(curLang, {
          es: 'Revisá tu conexión e intentá nuevamente.',
          en: 'Check your connection and try again.',
          pt: 'Verifique sua conexão e tente novamente.',
        }),
        'danger',
      );
    } finally {
      setSavingParking(false);
    }
  };

  // Submit community SignReport (strictly requires an active signed-in session)
  const handleCreateReport = async (payload: {
    lat: number;
    lng: number;
    street: string;
    altura: string;
    lado: 'I' | 'D' | '';
    barrio: string;
    category: SignReportCategory;
    schedule: SignReportSchedule;
    note: string;
  }) => {
    const curLang = langRef.current;
    if (!userRef.current) {
      pushToast(
        tr(curLang, { es: 'Iniciá sesión primero', en: 'Sign in first', pt: 'Entre primeiro' }),
        tr(curLang, {
          es: 'Para reportar un cartel debés ingresar con tu cuenta de Google.',
          en: 'Sign in with your Google account to report a street sign.',
          pt: 'Entre com sua conta Google para relatar uma placa.',
        }),
        'warn',
      );
      setReportDraft(null);
      setReportPickMode(false);
      return;
    }
    setSubmittingReport(true);
    try {
      const fb = await ensureFirebaseReady();
      if (!fb.auth.currentUser) {
        pushToast(
          tr(curLang, { es: 'Sesión requerida', en: 'Sign-in required', pt: 'Login necessário' }),
          tr(curLang, {
            es: 'Volvé a iniciar sesión con Google para publicar el reporte.',
            en: 'Please sign in with Google again to publish the report.',
            pt: 'Entre novamente com o Google para publicar o relato.',
          }),
          'warn',
        );
        setReportDraft(null);
        setReportPickMode(false);
        return;
      }
      const created = await fb.createSignReport(payload);
      setReports((prev) => {
        const next = [created, ...prev.filter((x) => x.id !== created.id)];
        if (prev.length > 0) fb.updateSignReportsCache(next);
        else fb.prependSignReportToCache(created);
        return next;
      });
      setLayers((prev) => (prev.community ? prev : { ...prev, community: true }));
      setReportDraft(null);
      setReportPickMode(false);
      pushToast(
        tr(curLang, { es: 'Reporte publicado', en: 'Report published', pt: 'Relato publicado' }),
        `${localizeReportCategory(payload.category, curLang)} · ${payload.street}.`,
        'ok',
      );
    } catch (err) {
      const msg = err instanceof Error ? err.message : '';
      if (msg.startsWith('RATE_LIMIT_ACTIVE:')) {
        const secs = msg.split(':')[1] || '60';
        pushToast(
          tr(curLang, { es: 'Esperá un momento', en: 'Please wait a moment', pt: 'Aguarde um momento' }),
          tr(curLang, {
            es: `Por seguridad podés publicar 1 reporte por minuto. Intentá de nuevo en ~${secs} s.`,
            en: `For safety, you can publish 1 report per minute. Try again in ~${secs} s.`,
            pt: `Por segurança, você pode publicar 1 relato por minuto. Tente novamente em ~${secs} s.`,
          }),
          'warn',
        );
      } else {
        pushToast(
          tr(curLang, { es: 'Error al publicar', en: 'Could not publish', pt: 'Erro ao publicar' }),
          tr(curLang, {
            es: 'Verificá los campos e intentá de nuevo.',
            en: 'Check the fields and try again.',
            pt: 'Verifique os campos e tente novamente.',
          }),
          'danger',
        );
      }
    } finally {
      setSubmittingReport(false);
    }
  };

  const handleVote = async (reportId: string, vote: 'confirm' | 'gone') => {
    const authCtx = await ensureSignedIn();
    if (!authCtx) return;
    const prevSummary = votesByReportRef.current[reportId];
    if (prevSummary?.mine === vote) return;
    const curLang = langRef.current;
    try {
      await authCtx.fb.voteSignReport(reportId, vote, {
        knownExistingVote: prevSummary?.mine,
      });
      // Optimistically update vote counts in state & persistent cache (avoids re-reading up to 200 docs!)
      const prevMine = prevSummary?.mine;
      let confirm = prevSummary?.confirm ?? 0;
      let gone = prevSummary?.gone ?? 0;
      if (prevMine === 'confirm') confirm = Math.max(0, confirm - 1);
      else if (prevMine === 'gone') gone = Math.max(0, gone - 1);
      if (vote === 'confirm') confirm += 1;
      else gone += 1;
      const loadedAtMs = Date.now();
      authCtx.fb.saveCachedVoteSummary(reportId, {
        confirm,
        gone,
        mine: vote,
        uid: authCtx.user.uid,
        loadedAtMs,
      });
      setVotesByReport((prev) => ({
        ...prev,
        [reportId]: { confirm, gone, mine: vote, loading: false, loadedAtMs },
      }));
      pushToast(
        vote === 'confirm'
          ? tr(curLang, { es: 'Confirmación registrada', en: 'Confirmation saved', pt: 'Confirmação registrada' })
          : tr(curLang, {
              es: 'Reporte marcado como desactualizado',
              en: 'Report marked as outdated',
              pt: 'Relato marcado como desatualizado',
            }),
        tr(curLang, {
          es: 'Gracias por ayudar a mantener el mapa al día.',
          en: 'Thanks for helping keep the map up to date.',
          pt: 'Obrigado por ajudar a manter o mapa atualizado.',
        }),
        'ok',
      );
    } catch {
      pushToast(
        tr(curLang, { es: 'No se pudo registrar el voto', en: 'Could not save vote', pt: 'Não foi possível votar' }),
        tr(curLang, { es: 'Intentá nuevamente.', en: 'Please try again.', pt: 'Tente novamente.' }),
        'danger',
      );
    }
  };

  // Search barrio (instant local, accent-insensitive), saved history, or CABA street address (cached Nominatim)
  const handleSearch = async (e: React.FormEvent) => {
    e.preventDefault();
    const q = searchText.trim();
    if (!q) return;
    const curLang = langRef.current;
    const qNorm = normalizeDiacritics(q);

    const historyHit = searchHistory.find((h) => normalizeDiacritics(h.label) === qNorm);
    if (historyHit) {
      setSearchAnchor({ lng: historyHit.lng, lat: historyHit.lat, label: historyHit.label });
      recordSearchHistory(historyHit.label, historyHit.lat, historyHit.lng, historyHit.sub);
      mapHandleRef.current?.flyTo(historyHit.lng, historyHit.lat, 16);
      return;
    }

    const barrioMatch = BARRIOS_SEARCH_INDEX.find((b) => b.norm.includes(qNorm))?.item;
    if (barrioMatch && !/\d/.test(q)) {
      setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
      recordSearchHistory(barrioMatch.name, barrioMatch.center[1], barrioMatch.center[0], 'CABA');
      mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      return;
    }
    if (qNorm.length < 3) {
      pushToast(
        tr(curLang, { es: 'Búsqueda muy corta', en: 'Query too short', pt: 'Busca muito curta' }),
        tr(curLang, {
          es: 'Escribí al menos 3 letras o elegí un barrio.',
          en: 'Type at least 3 letters or pick a neighborhood.',
          pt: 'Digite pelo menos 3 letras ou escolha um bairro.',
        }),
        'info',
      );
      return;
    }

    const cacheMap = readGeocodeCache();
    const cachedHit = cacheMap[qNorm];
    if (cachedHit && Date.now() - cachedHit.ts < GEOCODE_CACHE_TTL_MS) {
      setSearchAnchor({ lng: cachedHit.lng, lat: cachedHit.lat, label: q });
      recordSearchHistory(q, cachedHit.lat, cachedHit.lng, 'CABA');
      mapHandleRef.current?.flyTo(cachedHit.lng, cachedHit.lat, 16.5);
      return;
    }

    if (appSettingsRef.current.offlineMode) {
      if (barrioMatch) {
        setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
        recordSearchHistory(barrioMatch.name, barrioMatch.center[1], barrioMatch.center[0], 'CABA');
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast(
          t(curLang, 'offlineModeTitle'),
          tr(curLang, {
            es: 'Buscá por barrio local o desactivá "Modo sin conexión" en Ajustes para geocodificar calles.',
            en: 'Search local neighborhoods or disable Offline Mode in Settings to geocode street addresses.',
            pt: 'Busque bairros locais ou desative o Modo offline nos Ajustes para geocodificar endereços.',
          }),
          'warn',
        );
      }
      return;
    }

    const nowMs = Date.now();
    if (nowMs < nominatimBackoffUntilRef.current) {
      if (barrioMatch) {
        setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
        recordSearchHistory(barrioMatch.name, barrioMatch.center[1], barrioMatch.center[0], 'CABA');
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast(
          tr(curLang, {
            es: 'Buscador temporalmente limitado',
            en: 'Search temporarily rate-limited',
            pt: 'Busca temporariamente limitada',
          }),
          tr(curLang, {
            es: 'Esperá unos segundos antes de buscar otra dirección.',
            en: 'Please wait a few seconds before searching another address.',
            pt: 'Aguarde alguns segundos antes de buscar outro endereço.',
          }),
          'warn',
        );
      }
      return;
    }

    searchAbortRef.current?.abort();
    const controller = new AbortController();
    searchAbortRef.current = controller;
    setSearching(true);
    let timeoutId: number | null = null;
    try {
      // Respect Nominatim 1 req/sec policy on client
      const waitMs = 1100 - (Date.now() - lastNominatimAtRef.current);
      if (waitMs > 0) {
        await new Promise((resolve) => window.setTimeout(resolve, waitMs));
        if (controller.signal.aborted) return;
      }
      lastNominatimAtRef.current = Date.now();
      timeoutId = window.setTimeout(() => controller.abort(), 8000);

      const url = `https://nominatim.openstreetmap.org/search?format=json&limit=1&bounded=1&viewbox=-58.532,-34.526,-58.334,-34.706&q=${encodeURIComponent(
        `${q}, Ciudad Autónoma de Buenos Aires, Argentina`,
      )}`;
      const res = await fetch(url, { signal: controller.signal });
      if (res.status === 429 || res.status === 403 || res.status >= 500) {
        const retryAfterSec = Number(res.headers.get('retry-after')) || 60;
        nominatimBackoffUntilRef.current = Date.now() + Math.min(300, Math.max(15, retryAfterSec)) * 1000;
        throw new Error(`HTTP_${res.status}`);
      }
      if (res.ok) {
        const arr = (await res.json()) as Array<{ lon: string; lat: string; display_name: string }>;
        if (arr.length > 0) {
          const lng = parseFloat(arr[0].lon);
          const lat = parseFloat(arr[0].lat);
          if (Number.isFinite(lng) && Number.isFinite(lat)) {
            writeGeocodeCache(qNorm, lng, lat);
            setSearchAnchor({ lng, lat, label: q });
            recordSearchHistory(q, lat, lng, 'CABA');
            mapHandleRef.current?.flyTo(lng, lat, 16.5);
            return;
          }
        }
      }
      if (barrioMatch) {
        setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
        recordSearchHistory(barrioMatch.name, barrioMatch.center[1], barrioMatch.center[0], 'CABA');
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast(
          tr(curLang, { es: 'Sin resultados en CABA', en: 'No results in Buenos Aires', pt: 'Sem resultados em Buenos Aires' }),
          tr(curLang, {
            es: `No encontramos "${q}" dentro de la Ciudad de Buenos Aires.`,
            en: `We could not find "${q}" within Buenos Aires City.`,
            pt: `Não encontramos "${q}" dentro da Cidade de Buenos Aires.`,
          }),
          'info',
        );
      }
    } catch (err) {
      if ((err as { name?: string })?.name === 'AbortError') return;
      if (barrioMatch) {
        setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
        recordSearchHistory(barrioMatch.name, barrioMatch.center[1], barrioMatch.center[0], 'CABA');
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast(
          tr(curLang, { es: 'No se pudo buscar ahora', en: 'Search unavailable right now', pt: 'Não foi possível buscar agora' }),
          tr(curLang, {
            es: 'Verificá tu conexión o probá buscando por barrio.',
            en: 'Check your connection or try searching by neighborhood.',
            pt: 'Verifique sua conexão ou tente buscar por bairro.',
          }),
          'warn',
        );
      }
    } finally {
      if (timeoutId !== null) window.clearTimeout(timeoutId);
      if (searchAbortRef.current === controller) {
        searchAbortRef.current = null;
        setSearching(false);
      }
    }
  };

  // Quick time scenario helpers (always in ART UTC-3)
  const applyQuickScenario = (kind: 'live' | 'eve_1930' | 'night_22' | 'sat_10') => {
    if (kind === 'live') {
      setTimeMode('live');
      setStayHours(3);
      return;
    }
    const nowArt = toArtParts(liveNowMs);
    if (kind === 'eve_1930') {
      // Pick next weekday (Mon-Thu) at 19:30
      let ms = artDateTimeToEpochMs(nowArt.isoDate, '19:30');
      while ([0, 5, 6].includes(toArtParts(ms).dow) || resolveHolidayName(toArtParts(ms).isoDate, HOLIDAY_MAP) !== null) {
        ms += 86_400_000;
      }
      setCustomStartMs(ms);
      setTimeMode('custom');
      setStayHours(3);
    } else if (kind === 'night_22') {
      let ms = artDateTimeToEpochMs(nowArt.isoDate, '22:00');
      while ([0, 5, 6].includes(toArtParts(ms).dow) || resolveHolidayName(toArtParts(ms).isoDate, HOLIDAY_MAP) !== null) {
        ms += 86_400_000;
      }
      setCustomStartMs(ms);
      setTimeMode('custom');
      setStayHours(11);
    } else if (kind === 'sat_10') {
      let ms = artDateTimeToEpochMs(nowArt.isoDate, '10:00');
      while (toArtParts(ms).dow !== 6) ms += 86_400_000;
      setCustomStartMs(ms);
      setTimeMode('custom');
      setStayHours(4);
    }
  };

  const toggleLayer = async (k: keyof LayerVisibility) => {
    if (k === 'community' && !layers.community) {
      if (appSettingsRef.current.offlineMode) {
        const curLang = langRef.current;
        pushToast(
          t(curLang, 'offlineModeTitle'),
          tr(curLang, {
            es: 'Desactivalo en Ajustes para cargar reportes comunitarios.',
            en: 'Disable Offline Mode in Settings to load community reports.',
            pt: 'Desative o Modo offline nos Ajustes para carregar relatos comunitários.',
          }),
          'warn',
        );
        return;
      }
      if (!user) {
        const authCtx = await ensureSignedIn();
        if (!authCtx) return;
        setLayers((prev) => ({ ...prev, community: true }));
        return;
      }
    }
    const nextLayers: LayerVisibility = { ...layers, [k]: !layers[k] };
    if (k === 'onlyMapillaryAlerts' && nextLayers.onlyMapillaryAlerts) nextLayers.veredas = true;
    setLayers(nextLayers);
    // Clear stale selection, map highlight, and inspector if its layer was just turned off
    setSelected((cur) => (cur && isSelectedFeatureVisibleInLayers(cur, nextLayers) ? cur : null));
  };

  // Stable callbacks for React.memo(ParkingMap)
  const handleMapSelectFeature = useCallback((f: SelectedFeature) => {
    setSelected(f);
    if (f) setDrawerCollapsed(false);
    else if (window.innerWidth <= 920) setDrawerCollapsed(true);
  }, []);

  const handleMapPickReportLocation = useCallback(
    (info: {
      lng: number;
      lat: number;
      street: string;
      altura: string;
      lado: 'I' | 'D' | '';
      barrio: string;
    }) => {
      if (!userRef.current) return;
      setReportDraft(info);
    },
    [],
  );

  const handleMapMoveEnd = useCallback((view: MapViewport) => {
    setMapCenter({ lng: view.lng, lat: view.lat });
    savePreferencesPatch({ mapView: view });
  }, []);

  const handleMapGpsUpdate = useCallback((lng: number, lat: number, ts: number) => {
    const st = syncFromGpsTimestamp(ts);
    setClockStatus(st);
    if (lat >= -34.72 && lat <= -34.51 && lng >= -58.55 && lng <= -58.32) {
      setGpsCenter({ lng, lat });
    }
  }, []);

  const handleCalculateRoute = useCallback(
    async (
      destination: { lng: number; lat: number },
      destinationLabel: string,
      mode: ParkingRouteMode,
      isToParkedCar = false,
    ) => {
      if (routeLoading) return;
      let origin = gpsCenter;
      if (!origin) {
        if (typeof navigator === 'undefined' || !navigator.geolocation) {
          pushToast(t(lang, 'routeOnMapBtn'), t(lang, 'routeNeedGpsToast'), 'warn');
          return;
        }
        setRouteLoading(true);
        origin = await new Promise<{ lng: number; lat: number } | null>((resolve) => {
          navigator.geolocation.getCurrentPosition(
            (pos) => {
              const fix = { lng: pos.coords.longitude, lat: pos.coords.latitude };
              setGpsCenter(fix);
              resolve(fix);
            },
            () => resolve(null),
            { enableHighAccuracy: true, timeout: 8000, maximumAge: 30_000 },
          );
        });
        if (!origin) {
          setRouteLoading(false);
          pushToast(t(lang, 'routeOnMapBtn'), t(lang, 'routeNeedGpsToast'), 'warn');
          return;
        }
      } else {
        setRouteLoading(true);
      }
      try {
        const result = await calculateParkingRoute({
          origin,
          destination,
          destinationLabel,
          mode,
          offlineMode: appSettings.offlineMode,
          isToParkedCar,
        });
        setActiveRoute(result);
        mapHandleRef.current?.fitBounds?.(computeRouteBounds(result));
      } finally {
        setRouteLoading(false);
      }
    },
    [appSettings.offlineMode, gpsCenter, lang, pushToast, routeLoading],
  );

  const streetRouteContextValue = useMemo(
    () => ({
      onCalculateRoute: (target: { lng: number; lat: number; label: string }) => {
        void handleCalculateRoute({ lng: target.lng, lat: target.lat }, target.label, 'driving', false);
      },
      routeLoading,
    }),
    [handleCalculateRoute, routeLoading],
  );

  // Derive active nearby distance anchor (only active when nearbyEnabled === true)
  const nearbyCenter = useMemo<{ lng: number; lat: number } | null>(() => {
    if (!appSettings.nearbyEnabled) return null;
    if (appSettings.nearbyAnchor === 'gps') return gpsCenter ?? mapCenter;
    if (appSettings.nearbyAnchor === 'search') return searchAnchor ?? mapCenter;
    if (appSettings.nearbyAnchor === 'center') return mapCenter;
    return searchAnchor ?? gpsCenter ?? mapCenter;
  }, [appSettings.nearbyEnabled, appSettings.nearbyAnchor, gpsCenter, searchAnchor, mapCenter]);

  const nearbyRadiusMeters = appSettings.nearbyEnabled ? appSettings.nearbyRadiusMeters : null;

  // Resident MiBA 300 m home anchor (renders emerald circle on map + exact distance badge on metered blocks)
  const residentMibaCenter = useMemo<{ lng: number; lat: number } | null>(() => {
    if (
      !appSettings.residentMibaEnabled ||
      typeof appSettings.residentMibaLat !== 'number' ||
      typeof appSettings.residentMibaLng !== 'number'
    ) {
      return null;
    }
    return { lat: appSettings.residentMibaLat, lng: appSettings.residentMibaLng };
  }, [appSettings.residentMibaEnabled, appSettings.residentMibaLat, appSettings.residentMibaLng]);

  // Ordered & visible map layer chips (syncs custom reorder from Settings)
  const orderedVisibleLayerChips = useMemo<LayerChipKey[]>(() => {
    const visibleSet = new Set<LayerChipKey>(appSettings.visibleLayerChips);
    const ordered: LayerChipKey[] = [];
    for (const key of appSettings.layerChipOrder) {
      if (visibleSet.has(key) && !ordered.includes(key)) ordered.push(key);
    }
    for (const key of ALL_LAYER_CHIP_KEYS) {
      if (visibleSet.has(key) && !ordered.includes(key)) ordered.push(key);
    }
    return ordered;
  }, [appSettings.layerChipOrder, appSettings.visibleLayerChips]);

  const artStart = toArtParts(activeStartMs);
  const isNightTime = artStart.hour >= 20 || artStart.hour < 6;
  const todayHolidayName = resolveHolidayName(artStart.isoDate, HOLIDAY_MAP) ?? undefined;
  const tomorrowIso = toArtParts(activeStartMs + 86_400_000).isoDate;
  const tomorrowHolidayName = resolveHolidayName(tomorrowIso, HOLIDAY_MAP) ?? undefined;

  // Lazy weather snapshot (Open-Meteo via /api/clima) when flood or tree layers are active
  const [climaSnapshot, setClimaSnapshot] = useState<CabaClimaSnapshot | null>(null);
  const [liveCortes, setLiveCortes] = useState<GeoJSON.Feature[]>([]);
  const [liveCortesStatus, setLiveCortesStatus] = useState<string>('');

  useEffect(() => {
    if (appSettings.offlineMode || (!layers.riesgoHidrico && !layers.arboladoRiesgo) || climaSnapshot) return;
    let cancelled = false;
    fetch('/api/clima')
      .then((r) => (r.ok ? r.json() : null))
      .then((data) => {
        if (!cancelled && data && typeof data === 'object') {
          setClimaSnapshot(data as CabaClimaSnapshot);
        }
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [layers.riesgoHidrico, layers.arboladoRiesgo, appSettings.offlineMode, climaSnapshot]);

  useEffect(() => {
    if (appSettings.offlineMode || !layers.cortesTransito || liveCortesStatus) return;
    let cancelled = false;
    fetch('/api/cortes')
      .then((r) => (r.ok ? r.json() : null))
      .then((data) => {
        if (!cancelled && data && typeof data === 'object') {
          if (Array.isArray(data.features)) {
            setLiveCortes(data.features as GeoJSON.Feature[]);
          }
          setLiveCortesStatus(data.live ? 'live' : 'offline');
        }
      })
      .catch(() => {
        if (!cancelled) setLiveCortesStatus('offline');
      });
    return () => {
      cancelled = true;
    };
  }, [layers.cortesTransito, appSettings.offlineMode, liveCortesStatus]);

  // Memoize selected vereda evaluation & Blinkay normalization so reminderPreview & inspector share 1 computation
  const selectedVeredaRule = selected?.type === 'vereda' ? selected.props.rule : null;
  const selectedVeredaConv = selected?.type === 'vereda' ? Number(selected.props.conv || 0) : 0;
  const selectedVeredaEval = useMemo(
    () =>
      selectedVeredaRule !== null
        ? evaluateVeredaWindow(selectedVeredaRule, evalStartMs, stayHours, HOLIDAY_MAP, liveNowMs, selectedVeredaConv)
        : null,
    [selectedVeredaRule, selectedVeredaConv, evalStartMs, stayHours, liveNowMs],
  );
  const selectedVeredaCalle = selected?.type === 'vereda' ? selected.props.calle : '';
  const selectedVeredaAlt = selected?.type === 'vereda' ? selected.props.alt : '';
  const selectedVeredaBlinkayAddr = useMemo(
    () =>
      selectedVeredaRule === 5 || selectedVeredaRule === 6
        ? normalizeStreetForBlinkay(selectedVeredaCalle, selectedVeredaAlt)
        : '',
    [selectedVeredaRule, selectedVeredaCalle, selectedVeredaAlt],
  );

  // Reminder preview target (for selected vereda/cajon or global window)
  const reminderPreview = useMemo(() => {
    if (selected?.type === 'vereda' && selectedVeredaEval?.nextChangeMs) {
      const isMed = selected.props.rule === 5 || selected.props.rule === 6;
      return {
        title: `${selected.props.calle} ${selected.props.alt}`,
        atMs: selectedVeredaEval.nextChangeMs,
        isMed,
        crosses: selectedVeredaEval.crossesChange,
      };
    }
    if (aveWindow.crossesIntoActive && aveWindow.firstOnMs) {
      return {
        title: tr(lang, { es: 'Avenidas (7–21 h)', en: 'Avenues (7am–9pm)', pt: 'Avenidas (7h–21h)' }),
        atMs: aveWindow.firstOnMs,
        isMed: false,
        crosses: true,
      };
    }
    if (medWindow.crossesIntoActive && medWindow.firstOnMs) {
      return {
        title: tr(lang, { es: 'Zona Medida / Cajones', en: 'Metered / Loading Bays', pt: 'Área Rotativa / Baias' }),
        atMs: medWindow.firstOnMs,
        isMed: true,
        crosses: true,
      };
    }
    if (medWindow.nowActive && medWindow.firstOffMs) {
      return {
        title: tr(lang, { es: 'Cierre horario Medido', en: 'Metered hours end', pt: 'Fim do horário rotativo' }),
        atMs: medWindow.firstOffMs,
        isMed: true,
        crosses: false,
      };
    }
    return null;
  }, [selected, selectedVeredaEval, aveWindow, medWindow, lang]);

  return (
    <div className="app-shell">
      {/* Toasts */}
      <div className="toast-host" role="status" aria-live="polite">
        {toasts.map((toastItem) => (
          <div key={toastItem.id} className={`toast ${toastItem.tone}`}>
            <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8 }}>
              <strong>{toastItem.title}</strong>
              <button
                type="button"
                style={{ background: 'none', border: 'none', color: 'var(--muted)', cursor: 'pointer' }}
                onClick={() => setToasts((p) => p.filter((x) => x.id !== toastItem.id))}
                aria-label={t(lang, 'close')}
              >
                <X size={13} />
              </button>
            </div>
            <div style={{ color: 'var(--muted)', marginTop: 3, lineHeight: 1.35 }}>{toastItem.body}</div>
            {toastItem.actionHref && (
              <div style={{ marginTop: 6 }}>
                <a
                  href={toastItem.actionHref}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="btn primary chip"
                >
                  <ExternalLink size={12} /> {toastItem.actionLabel || t(lang, 'open')}
                </a>
              </div>
            )}
          </div>
        ))}
      </div>

      {/* Top Header */}
      <header className="top-bar">
        <div className="brand">
          <div className="brand-mark">E</div>
          <div>
            <h1>{t(lang, 'appName')} · CABA</h1>
            <p>
              {tr(lang, { es: 'Hora oficial ART:', en: 'Official ART time:', pt: 'Hora oficial ART:' })}{' '}
              <strong>{fmtArtShort(activeStartMs, liveNowMs)}</strong>
              {timeMode === 'custom'
                ? tr(lang, { es: ' (simulada)', en: ' (planned)', pt: ' (simulada)' })
                : ''}{' '}
              ·{' '}
              {clockStatus.source === 'server'
                ? tr(lang, { es: 'sincronizada', en: 'synced', pt: 'sincronizada' })
                : clockStatus.source === 'gps'
                  ? 'GPS'
                  : tr(lang, { es: 'reloj local', en: 'local clock', pt: 'relógio local' })}
              {todayHolidayName
                ? ` · ${tr(lang, { es: 'Feriado', en: 'Holiday', pt: 'Feriado' })}: ${todayHolidayName}`
                : ''}
            </p>
          </div>
        </div>

        {/* Search + Time Presets + Auth */}
        <div className="bar-group">
          <form onSubmit={handleSearch} style={{ display: 'flex', gap: 4 }}>
            <input
              className="input"
              style={{ width: 175 }}
              value={searchText}
              onChange={(e) => setSearchText(e.target.value)}
              placeholder={
                appSettings.offlineMode
                  ? t(lang, 'searchOfflineHint')
                  : t(lang, 'searchPlaceholder')
              }
              aria-label={t(lang, 'searchPlaceholder')}
              list="caba-barrios-list"
            />
            <datalist id="caba-barrios-list">
              {appSettings.saveSearchHistory &&
                searchHistory.map((h) => (
                  <option key={`hist-${h.label}`} value={h.label}>
                    {`🕒 ${h.label}`}
                  </option>
                ))}
              {BARRIOS_LIST.map((b) => (
                <option key={b.name} value={b.name} />
              ))}
            </datalist>
            <button
              className="btn"
              type="submit"
              disabled={searching}
              title={t(lang, 'searchPlaceholder')}
              aria-label={t(lang, 'searchPlaceholder')}
            >
              <Search size={13} />
            </button>
          </form>

          <div className="bar-group">
            <button
              type="button"
              className={`btn chip ${timeMode === 'live' ? 'primary' : ''}`}
              onClick={() => applyQuickScenario('live')}
            >
              <Clock size={12} /> {t(lang, 'now')}
            </button>
            <button
              type="button"
              className="btn chip"
              onClick={() => applyQuickScenario('eve_1930')}
              title={tr(lang, {
                es: 'Simular día hábil 19:30 (3 h)',
                en: 'Simulate weekday 19:30 (3h)',
                pt: 'Simular dia útil 19:30 (3h)',
              })}
            >
              19:30
            </button>
            <button
              type="button"
              className="btn chip"
              onClick={() => applyQuickScenario('night_22')}
              title={tr(lang, {
                es: 'Simular noche hábil 22:00 (11 h)',
                en: 'Simulate weekday night 22:00 (11h)',
                pt: 'Simular noite útil 22:00 (11h)',
              })}
            >
              22:00 (11h)
            </button>
            <button
              type="button"
              className="btn chip"
              onClick={() => applyQuickScenario('sat_10')}
              title={tr(lang, {
                es: 'Simular Sábado 10:00 (4 h)',
                en: 'Simulate Saturday 10:00 (4h)',
                pt: 'Simular Sábado 10:00 (4h)',
              })}
            >
              {tr(lang, { es: 'Sáb 10:00', en: 'Sat 10:00', pt: 'Sáb 10:00' })}
            </button>

            <input
              type="time"
              className="input"
              style={{ padding: '3px 6px' }}
              value={`${String(artStart.hour).padStart(2, '0')}:${String(artStart.minute).padStart(2, '0')}`}
              onChange={(e) => {
                const ms = artDateTimeToEpochMs(artStart.isoDate, e.target.value || '15:00');
                setCustomStartMs(ms);
                setTimeMode('custom');
              }}
              aria-label={tr(lang, {
                es: 'Hora de llegada (hora oficial Buenos Aires)',
                en: 'Arrival time (Buenos Aires official time)',
                pt: 'Horário de chegada (hora oficial de Buenos Aires)',
              })}
              title={tr(lang, {
                es: 'Hora de llegada (hora oficial Buenos Aires)',
                en: 'Arrival time (Buenos Aires official time)',
                pt: 'Horário de chegada (hora oficial de Buenos Aires)',
              })}
            />
            <select
              className="select"
              style={{ padding: '4px 6px' }}
              value={stayHours}
              onChange={(e) => setStayHours(Number(e.target.value))}
              aria-label={t(lang, 'timeStayDuration')}
              title={t(lang, 'timeStayDuration')}
            >
              {[1, 2, 3, 4, 5, 6, 8, 10, 11, 12, 14].map((h) => (
                <option key={h} value={h}>
                  {h} h
                </option>
              ))}
            </select>
          </div>

          <button
            type="button"
            className={`btn chip ${reportPickMode ? 'danger' : ''}`}
            disabled={!user}
            onClick={() => {
              if (!user) return;
              setReportPickMode((v) => !v);
            }}
            title={
              user
                ? t(lang, 'reportSignTooltip')
                : tr(lang, {
                    es: 'Iniciá sesión con Google para reportar carteles',
                    en: 'Sign in with Google to report signs',
                    pt: 'Entre com o Google para relatar placas',
                  })
            }
          >
            {user ? <Flag size={12} /> : <Lock size={11} />}{' '}
            {reportPickMode
              ? tr(lang, { es: 'Tocá el mapa…', en: 'Tap the map…', pt: 'Toque no mapa…' })
              : user
                ? t(lang, 'reportSignTooltip')
                : tr(lang, { es: 'Reportar', en: 'Report', pt: 'Relatar' })}
          </button>

          <button
            type="button"
            className={`btn chip ${appSettings.nearbyEnabled ? 'radius-on' : ''}`}
            onClick={() => setSettingsOpen(true)}
            title={t(lang, 'settingsTooltip')}
            aria-label={t(lang, 'settingsTooltip')}
          >
            <Settings size={13} />
          </button>

          <button
            type="button"
            className="btn chip"
            onClick={() => updateAppSettings({ themeMode: darkMode ? 'light' : 'dark' })}
            title={darkMode ? t(lang, 'themeToLight') : t(lang, 'themeToDark')}
            aria-label={darkMode ? t(lang, 'themeToLight') : t(lang, 'themeToDark')}
          >
            {darkMode ? <Sun size={13} /> : <Moon size={13} />}
          </button>

          {user ? (
            <button
              type="button"
              className="btn chip"
              onClick={async () => {
                const fb = await ensureFirebaseReady();
                await fb.signOutUser();
              }}
              title={`${t(lang, 'signOut')} (${user.displayName || user.email || ''})`}
            >
              <LogOut size={12} /> {user.displayName?.split(' ')[0] || tr(lang, { es: 'Cuenta', en: 'Account', pt: 'Conta' })}
            </button>
          ) : (
            <button type="button" className="btn chip primary" onClick={handleManualSignIn}>
              <LogIn size={12} /> {t(lang, 'signIn')}
            </button>
          )}
        </div>
      </header>

      {/* Clock Skew Warning OR Embedded Preview Auth Fallback OR Active Window Ribbon */}
      {clockStatus.hasSignificantSkew && (
        <div
          className="ribbon"
          role="alert"
          style={{ background: 'rgba(239,68,68,0.14)', color: '#ef4444', fontWeight: 600 }}
        >
          <span>
            <AlertTriangle size={13} style={{ verticalAlign: 'middle', marginRight: 5 }} />
            {t(lang, 'timeClockSkewWarning', {
              mins: Math.round(Math.abs(clockStatus.skewMs) / 60_000),
            })}
          </span>
        </div>
      )}

      {authFallbackUrl && !user && (
        <div className="ribbon" style={{ background: 'rgba(37,99,235,0.14)' }}>
          <span>
            {tr(lang, {
              es: 'Para iniciar sesión con Google desde esta vista previa, abrí la app en tu navegador:',
              en: 'To sign in with Google from this preview, open the app in your browser:',
              pt: 'Para entrar com o Google a partir desta prévia, abra o app no navegador:',
            })}
          </span>
          <a
            href={authFallbackUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="btn primary chip"
          >
            <ExternalLink size={12} />{' '}
            {tr(lang, {
              es: 'Abrir en navegador para ingresar',
              en: 'Open in Browser to Sign In',
              pt: 'Abrir no navegador para entrar',
            })}
          </a>
        </div>
      )}

      <div className="ribbon">
        <div className="bar-group">
          <strong>
            {fmtArtShort(activeStartMs, liveNowMs)} → {fmtArtShort(activeStartMs + stayHours * 3600_000, liveNowMs)} (
            {stayHours} h)
          </strong>
          {aveWindow.crossesIntoActive && aveWindow.firstOnMs ? (
            <span className="badge danger">
              {tr(lang, {
                es: `⚠ Avenidas PROHIBIDAS desde ${fmtArtShort(aveWindow.firstOnMs, liveNowMs)}`,
                en: `⚠ Avenues NO PARKING from ${fmtArtShort(aveWindow.firstOnMs, liveNowMs)}`,
                pt: `⚠ Avenidas PROIBIDAS a partir de ${fmtArtShort(aveWindow.firstOnMs, liveNowMs)}`,
              })}
            </span>
          ) : !aveWindow.nowActive ? (
            <span className="badge temp">
              {tr(lang, {
                es: `⏱ Avenidas libres hasta ${aveWindow.nextOnMs ? fmtArtShort(aveWindow.nextOnMs, liveNowMs) : 'próx. hábil'}`,
                en: `⏱ Avenues free until ${aveWindow.nextOnMs ? fmtArtShort(aveWindow.nextOnMs, liveNowMs) : 'next weekday'}`,
                pt: `⏱ Avenidas livres até ${aveWindow.nextOnMs ? fmtArtShort(aveWindow.nextOnMs, liveNowMs) : 'próx. dia útil'}`,
              })}
            </span>
          ) : (
            <span className="badge warn">
              {tr(lang, {
                es: 'Avenidas prohibidas ahora (7–21 h)',
                en: 'Avenues no parking now (7am–9pm)',
                pt: 'Avenidas proibidas agora (7h–21h)',
              })}
            </span>
          )}

          {medWindow.crossesIntoActive && medWindow.firstOnMs ? (
            <span className="badge warn">
              {tr(lang, {
                es: `⚠ Medido y Cajones arrancan ${fmtArtShort(medWindow.firstOnMs, liveNowMs)} (${fmtDuration(medWindow.activeMins)} pagos)`,
                en: `⚠ Metered & Bays start ${fmtArtShort(medWindow.firstOnMs, liveNowMs)} (${fmtDuration(medWindow.activeMins)} paid)`,
                pt: `⚠ Rotativo e Baias começam ${fmtArtShort(medWindow.firstOnMs, liveNowMs)} (${fmtDuration(medWindow.activeMins)} pagos)`,
              })}
            </span>
          ) : medWindow.nowActive ? (
            <span className="badge paid">
              {tr(lang, {
                es: `Medido activo · ${fmtDuration(medWindow.activeMins)} pagos${medWindow.firstOffMs ? ` (gratis ${fmtArtHM(medWindow.firstOffMs)})` : ''}`,
                en: `Metered active · ${fmtDuration(medWindow.activeMins)} paid${medWindow.firstOffMs ? ` (free ${fmtArtHM(medWindow.firstOffMs)})` : ''}`,
                pt: `Rotativo ativo · ${fmtDuration(medWindow.activeMins)} pagos${medWindow.firstOffMs ? ` (grátis ${fmtArtHM(medWindow.firstOffMs)})` : ''}`,
              })}
            </span>
          ) : (
            <span className="badge ok">
              {tr(lang, {
                es: 'Medido gratis toda tu estadía',
                en: 'Metered parking free for your entire stay',
                pt: 'Rotativo grátis durante toda a estadia',
              })}
              {tomorrowHolidayName
                ? ` · ${tr(lang, { es: 'Mañana', en: 'Tomorrow', pt: 'Amanhã' })} ${fmtArtDayTag(activeStartMs + 86_400_000)}: ${tomorrowHolidayName}`
                : ''}
            </span>
          )}

          {centroWindow.nowActive ? (
            <span
              className="badge info"
              title={tr(lang, {
                es: 'Ley 5.786 prevé permiso REBAC (Lun–Vie 11–16 h), pero el GCBA mantiene actualmente la libre circulación sin trámite',
                en: 'Law 5.786 defines a REBAC permit (Mon–Fri 11am–4pm), though GCBA currently keeps free circulation open',
                pt: 'A Lei 5.786 prevê permissão REBAC (Seg–Sex 11h–16h), mas o GCBA mantém atualmente circulação livre',
              })}
            >
              {tr(lang, {
                es: 'Centro Ley 5.786 (11–16 h · libre circ. vigente)',
                en: 'Downtown Law 5.786 (11am–4pm · free entry active)',
                pt: 'Centro Lei 5.786 (11h–16h · circulação livre vigente)',
              })}
            </span>
          ) : centroWindow.crossesIntoActive && centroWindow.firstOnMs ? (
            <span
              className="badge info"
              title={tr(lang, {
                es: 'Ley 5.786 prevé permiso REBAC (Lun–Vie 11–16 h), pero el GCBA mantiene actualmente la libre circulación sin trámite',
                en: 'Law 5.786 defines a REBAC permit (Mon–Fri 11am–4pm), though GCBA currently keeps free circulation open',
                pt: 'A Lei 5.786 prevê permissão REBAC (Seg–Sex 11h–16h), mas o GCBA mantém atualmente circulação livre',
              })}
            >
              {tr(lang, {
                es: `Centro Ley 5.786 desde ${fmtArtShort(centroWindow.firstOnMs, liveNowMs)} (libre circ. vigente)`,
                en: `Downtown Law 5.786 from ${fmtArtShort(centroWindow.firstOnMs, liveNowMs)} (free entry active)`,
                pt: `Centro Lei 5.786 desde ${fmtArtShort(centroWindow.firstOnMs, liveNowMs)} (circulação livre vigente)`,
              })}
            </span>
          ) : null}

          {appSettings.offlineMode && (
            <span className="badge warn">
              <WifiOff size={11} /> {t(lang, 'offline')}
            </span>
          )}
        </div>

        <div className="bar-group">
          <a href="/privacy" target="_blank" rel="noopener noreferrer" style={{ color: 'var(--muted)', fontSize: 11 }}>
            {tr(lang, { es: 'Privacidad', en: 'Privacy', pt: 'Privacidade' })}
          </a>
        </div>
      </div>

      {/* Main Workspace */}
      <StreetRouteContext.Provider value={streetRouteContextValue}>
      <div className="workspace">
        <div className="map-pane">
          <ParkingMap
            darkMode={darkMode}
            initialView={initialMapViewRef.current}
            layers={layers}
            aveWindow={aveWindow}
            medWindow={medWindow}
            cajWindow={cajWindow}
            centroWindow={centroWindow}
            schoolWindow={schoolWindow}
            bancoWindow={bancoWindow}
            embajadaWindow={embajadaWindow}
            feriaActiveDows={feriaDowStates.activeNowDows}
            feriaCrossingDows={feriaDowStates.crossingDows}
            isNightTime={isNightTime}
            liveCortesFeatures={liveCortes}
            reports={reports}
            activeSession={activeSession}
            activeRoute={activeRoute}
            reportPickMode={Boolean(user && reportPickMode)}
            nearbyCenter={nearbyCenter}
            nearbyRadiusMeters={nearbyRadiusMeters}
            residentMibaCenter={residentMibaCenter}
            mapOrientation={appSettings.mapOrientation}
            selectedFeature={selected}
            highlightSelectedElement={appSettings.highlightSelectedElement}
            colorblindFriendly={appSettings.colorblindFriendly}
            reducedMotion={appSettings.reducedMotion}
            onSelectFeature={handleMapSelectFeature}
            onPickReportLocation={handleMapPickReportLocation}
            onMoveEnd={handleMapMoveEnd}
            onGpsUpdate={handleMapGpsUpdate}
            mapHandleRef={mapHandleRef}
          />

          {/* Floating Active In-App Route Summary Card */}
          {activeRoute && (
            <div
              className="glass-box"
              style={{
                position: 'absolute',
                left: 12,
                bottom: 52,
                zIndex: 18,
                maxWidth: 'min(360px, calc(100% - 24px))',
                padding: '9px 11px',
                borderRadius: 12,
                border: `1.5px solid ${
                  activeRoute.isToParkedCar
                    ? '#ff0080'
                    : activeRoute.mode === 'walking'
                      ? '#059669'
                      : '#2563eb'
                }`,
                display: 'flex',
                flexDirection: 'column',
                gap: 6,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
                <div style={{ minWidth: 0 }}>
                  <div
                    style={{
                      fontSize: 12.5,
                      fontWeight: 700,
                      overflow: 'hidden',
                      textOverflow: 'ellipsis',
                      whiteSpace: 'nowrap',
                      display: 'flex',
                      alignItems: 'center',
                      gap: 5,
                    }}
                  >
                    <Route size={14} color={activeRoute.isToParkedCar ? '#ff0080' : '#2563eb'} />
                    {activeRoute.isToParkedCar
                      ? t(lang, 'routeToParkedCarTitle')
                      : t(lang, 'routeToSelectedTitle', { dest: activeRoute.destinationLabel })}
                  </div>
                  <div style={{ fontSize: 12, fontWeight: 700, color: activeRoute.isToParkedCar ? '#ff0080' : 'var(--accent)', marginTop: 1 }}>
                    {formatRouteDistance(activeRoute.distanceMeters, appSettings.unitSystem)} · {formatRouteDuration(activeRoute.durationSeconds)}
                    {activeRoute.isStraightLineFallback && (
                      <span className="badge info" style={{ marginLeft: 6, fontSize: 10 }}>
                        {t(lang, 'routeOfflineStraightLine')}
                      </span>
                    )}
                  </div>
                </div>
                <button
                  type="button"
                  className="btn chip"
                  aria-label={t(lang, 'routeClearTooltip')}
                  title={t(lang, 'routeClearTooltip')}
                  onClick={() => setActiveRoute(null)}
                >
                  <X size={13} />
                </button>
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, alignItems: 'center' }}>
                <button
                  type="button"
                  className={`btn chip ${activeRoute.mode === 'driving' ? 'on primary' : ''}`}
                  disabled={routeLoading}
                  onClick={() => {
                    if (activeRoute.mode !== 'driving') {
                      void handleCalculateRoute(
                        activeRoute.destination,
                        activeRoute.destinationLabel,
                        'driving',
                        activeRoute.isToParkedCar,
                      );
                    }
                  }}
                >
                  <Car size={12} /> {t(lang, 'routeDriveMode')}
                </button>
                <button
                  type="button"
                  className={`btn chip ${activeRoute.mode === 'walking' ? 'on primary' : ''}`}
                  disabled={routeLoading}
                  onClick={() => {
                    if (activeRoute.mode !== 'walking') {
                      void handleCalculateRoute(
                        activeRoute.destination,
                        activeRoute.destinationLabel,
                        'walking',
                        activeRoute.isToParkedCar,
                      );
                    }
                  }}
                >
                  <Footprints size={12} /> {t(lang, 'routeWalkMode')}
                </button>
                {(() => {
                  const nav = buildPreferredNavLink(
                    activeRoute.destination.lat,
                    activeRoute.destination.lng,
                    appSettings.preferredNavApp,
                  );
                  return (
                    <a
                      href={nav.href}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="btn chip"
                    >
                      {t(lang, 'routeExternalNavBtn', { app: nav.appLabel })} <ExternalLink size={10} />
                    </a>
                  );
                })()}
              </div>
            </div>
          )}

          {/* Floating Layer Toggles (custom order + ES/EN/PT) + Compass North-Reset + Quick Distance Filter */}
          <div className="map-floating-top">
            <div className="glass-box layer-bar">
              {orderedVisibleLayerChips.map((chipKey) => {
                const label = localizeLayerChipLabel(chipKey, lang);
                if (chipKey === 'veredas') {
                  return (
                    <button
                      key={chipKey}
                      type="button"
                      className={`btn chip ${layers.veredas ? 'on' : ''}`}
                      onClick={() => toggleLayer('veredas')}
                    >
                      <LayerSwatch
                        chip="veredas"
                        colorblindFriendly={appSettings.colorblindFriendly}
                        onlyMapillaryAlerts={layers.onlyMapillaryAlerts}
                        aveWindow={aveWindow}
                        medWindow={medWindow}
                      />
                      {label}
                    </button>
                  );
                }
                if (chipKey === 'cajones') {
                  return (
                    <button
                      key={chipKey}
                      type="button"
                      className={`btn chip ${layers.cajones ? 'on' : ''}`}
                      onClick={() => toggleLayer('cajones')}
                    >
                      <LayerSwatch
                        chip="cajones"
                        colorblindFriendly={appSettings.colorblindFriendly}
                        cajWindow={cajWindow}
                      />
                      {label}
                    </button>
                  );
                }
                if (chipKey === 'zonasRestringidas') {
                  return (
                    <button
                      key={chipKey}
                      type="button"
                      className={`btn chip ${layers.zonasRestringidas ? 'on' : ''}`}
                      onClick={() => toggleLayer('zonasRestringidas')}
                    >
                      <LayerSwatch chip="zonasRestringidas" centroWindow={centroWindow} />
                      {label}
                    </button>
                  );
                }
                if (chipKey === 'community') {
                  return (
                    <span key={chipKey} style={{ display: 'inline-flex', gap: 4, alignItems: 'center' }}>
                      <button
                        type="button"
                        className={`btn chip ${layers.community ? 'on' : ''}`}
                        onClick={() => toggleLayer('community')}
                      >
                        <LayerSwatch chip="community" />
                        {label}
                        {user && layers.community ? ` (${loadingReports ? '…' : reports.length})` : ''}
                      </button>
                      {user && layers.community && (
                        <button
                          type="button"
                          className="btn chip"
                          disabled={loadingReports}
                          onClick={() => loadCommunityReports(true)}
                          title={t(lang, 'accountRefreshCommunityBtn')}
                          aria-label={t(lang, 'accountRefreshCommunityBtn')}
                        >
                          <RefreshCw size={12} />
                        </button>
                      )}
                    </span>
                  );
                }
                if (chipKey === 'onlyMapillaryAlerts') {
                  return (
                    <button
                      key={chipKey}
                      type="button"
                      className={`btn chip warn ${layers.onlyMapillaryAlerts ? 'on' : ''}`}
                      onClick={() => toggleLayer('onlyMapillaryAlerts')}
                    >
                      <LayerSwatch chip="onlyMapillaryAlerts" />
                      {label}
                    </button>
                  );
                }
                return (
                  <button
                    key={chipKey}
                    type="button"
                    className={`btn chip ${layers[chipKey] ? 'on' : ''}`}
                    onClick={() => toggleLayer(chipKey)}
                  >
                    <LayerSwatch chip={chipKey} />
                    {label}
                  </button>
                );
              })}
              {appSettings.mapOrientation === 'headingUp' && (
                <button
                  type="button"
                  className="btn chip"
                  onClick={() => mapHandleRef.current?.resetNorth?.()}
                  title={t(lang, 'mapNorthReset')}
                  aria-label={t(lang, 'mapNorthReset')}
                >
                  <Compass size={12} /> N
                </button>
              )}
              <label
                className={`btn chip ${appSettings.nearbyEnabled ? 'radius-on' : ''}`}
                style={{ gap: 3, padding: '2px 6px' }}
                title={t(lang, 'nearbyTitle')}
              >
                <Target size={11} />
                <select
                  aria-label={t(lang, 'nearbyTitle')}
                  value={appSettings.nearbyEnabled ? String(appSettings.nearbyRadiusMeters) : '0'}
                  onChange={(e) => {
                    const meters = Number(e.target.value);
                    if (meters <= 0) {
                      updateAppSettings({ nearbyEnabled: false });
                    } else {
                      updateAppSettings({ nearbyEnabled: true, nearbyRadiusMeters: meters });
                    }
                  }}
                  style={{
                    border: 'none',
                    background: 'transparent',
                    color: 'inherit',
                    fontSize: 'inherit',
                    fontWeight: 'inherit',
                    padding: 0,
                    cursor: 'pointer',
                    outline: 'none',
                  }}
                >
                  <option value="0" style={{ color: '#0f172a', background: '#ffffff' }}>
                    {tr(lang, { es: 'Radio: Todo', en: 'Radius: All', pt: 'Raio: Todos' })}
                  </option>
                  {[200, 400, 600, 1000, 1500, 2000, 3000].map((m) => (
                    <option key={m} value={String(m)} style={{ color: '#0f172a', background: '#ffffff' }}>
                      ≤ {fmtRadiusShort(m)}
                    </option>
                  ))}
                  {appSettings.nearbyEnabled &&
                    ![200, 400, 600, 1000, 1500, 2000, 3000].includes(appSettings.nearbyRadiusMeters) && (
                      <option
                        value={String(appSettings.nearbyRadiusMeters)}
                        style={{ color: '#0f172a', background: '#ffffff' }}
                      >
                        ≤ {fmtRadiusShort(appSettings.nearbyRadiusMeters)}
                      </option>
                    )}
                </select>
              </label>
            </div>
          </div>

          {/* Floating Dynamic Legend (collapsible via compact Leyenda button) */}
          {(layers.veredas ||
            layers.busZones ||
            layers.cajones ||
            layers.entornos ||
            layers.zonasRestringidas ||
            layers.extrasUrbanos ||
            layers.ciclovias ||
            layers.metrobus ||
            layers.garages ||
            layers.mapillary ||
            layers.delitoAutomotor ||
            layers.riesgoHidrico ||
            layers.cortesTransito ||
            layers.contenedores ||
            layers.playasPublicas ||
            layers.camarasControl ||
            layers.cargadoresEv ||
            layers.arboladoRiesgo ||
            layers.estadiosAcarreo ||
            layers.ochavas ||
            layers.driveways ||
            layers.reservas5m ||
            appSettings.nearbyEnabled ||
            residentMibaCenter ||
            layers.community) && (
            <div className="glass-box map-legend">
              <button
                type="button"
                className="btn chip"
                onClick={() => setLegendOpen((v) => !v)}
                aria-expanded={legendOpen}
                title={t(lang, 'legendTooltip')}
                style={{ padding: '2px 7px', fontSize: 10.5 }}
              >
                {legendOpen ? <ChevronDown size={11} /> : <ChevronUp size={11} />}
                {tr(lang, { es: 'Leyenda', en: 'Legend', pt: 'Legenda' })}
              </button>
              {legendOpen && (
                <>
                  {layers.veredas && layers.onlyMapillaryAlerts && (
                    <span>
                      <i className="swatch dashed" style={{ color: '#f97316' }} />{' '}
                      {tr(lang, {
                        es: '⚠ Cuadra con cartel Mapillary',
                        en: '⚠ Block with Mapillary sign',
                        pt: '⚠ Quadra com placa Mapillary',
                      })}
                    </span>
                  )}
                  {layers.veredas && !layers.onlyMapillaryAlerts && (
                    <>
                      <span>
                        <i
                          className="swatch"
                          style={{ background: appSettings.colorblindFriendly ? '#0072b2' : '#10b981' }}
                        />{' '}
                        {tr(lang, { es: 'Libre 24 h', en: 'Free 24h', pt: 'Livre 24h' })}
                      </span>
                      {(!aveWindow.nowActive || !medWindow.nowActive) && (
                        <span>
                          <i
                            className="swatch dashed"
                            style={{ color: appSettings.colorblindFriendly ? '#56b4e9' : '#84cc16' }}
                          />{' '}
                          {tr(lang, { es: 'Libre temporal', en: 'Temporarily free', pt: 'Livre temporário' })}
                        </span>
                      )}
                      {aveWindow.crossesIntoActive && aveWindow.firstOnMs ? (
                        <span>
                          <i className="swatch dashed" style={{ color: '#f97316' }} /> ⚠ Av.{' '}
                          {fmtArtShort(aveWindow.firstOnMs, liveNowMs)}
                        </span>
                      ) : aveWindow.nowActive ? (
                        <span>
                          <i
                            className="swatch"
                            style={{ background: appSettings.colorblindFriendly ? '#e69f00' : '#f59e0b' }}
                          />{' '}
                          {tr(lang, { es: 'Av. 7–21 h', en: 'Av. 7am–9pm', pt: 'Av. 7h–21h' })}
                        </span>
                      ) : null}
                      {medWindow.nowActive ? (
                        <>
                          <span>
                            <i className="swatch" style={{ background: '#3b82f6' }} />{' '}
                            {tr(lang, { es: 'Simple', en: 'Flat', pt: 'Simples' })}
                          </span>
                          <span>
                            <i
                              className="swatch"
                              style={{ background: appSettings.colorblindFriendly ? '#cc79a7' : '#8b5cf6' }}
                            />{' '}
                            {tr(lang, { es: 'Progresiva', en: 'Progressive', pt: 'Progressiva' })}
                          </span>
                        </>
                      ) : medWindow.crossesIntoActive && medWindow.firstOnMs ? (
                        <span>
                          <i className="swatch dashed" style={{ color: '#c026d3' }} /> ⚠{' '}
                          {tr(lang, { es: 'Medido', en: 'Metered', pt: 'Rotativo' })}{' '}
                          {fmtArtShort(medWindow.firstOnMs, liveNowMs)}
                        </span>
                      ) : null}
                      <span>
                        <i
                          className="swatch"
                          style={{ background: appSettings.colorblindFriendly ? '#d55e00' : '#ef4444' }}
                        />{' '}
                        {tr(lang, { es: 'Prohibido 24 h', en: 'No parking 24h', pt: 'Proibido 24h' })}
                      </span>
                    </>
                  )}
                  {layers.busZones && (
                    <span>
                      <i className="swatch" style={{ background: '#be123c', border: '1px solid #fde047' }} />{' '}
                      {localizeLayerChipLabel('busZones', lang)}
                    </span>
                  )}
                  {layers.ciclovias && (
                    <span>
                      <i className="swatch dashed" style={{ color: '#06b6d4' }} />{' '}
                      {localizeLayerChipLabel('ciclovias', lang)}
                    </span>
                  )}
                  {layers.metrobus && (
                    <span>
                      <i className="swatch" style={{ background: '#f43f5e' }} /> Metrobus
                    </span>
                  )}
                  {layers.cajones && (
                    <span>
                      <i
                        className="swatch dot"
                        style={{
                          background: cajWindow.nowActive
                            ? '#4f46e5'
                            : cajWindow.crossesIntoActive
                              ? '#f97316'
                              : appSettings.colorblindFriendly
                                ? '#56b4e9'
                                : '#84cc16',
                        }}
                      />{' '}
                      {localizeLayerChipLabel('cajones', lang)}
                    </span>
                  )}
                  {layers.entornos && (
                    <span>
                      <i className="swatch dot" style={{ background: '#d97706', border: '1.5px solid #fde047' }} />{' '}
                      {localizeLayerChipLabel('entornos', lang)} (E/+/!/X/S/$/D)
                    </span>
                  )}
                  {layers.zonasRestringidas && (
                    <span>
                      <i
                        className="swatch dashed"
                        style={{ color: centroWindow.nowActive ? '#e11d48' : '#a855f7' }}
                      />{' '}
                      {localizeLayerChipLabel('zonasRestringidas', lang)}
                    </span>
                  )}
                  {layers.extrasUrbanos && (
                    <>
                      <span>
                        <i className="swatch dashed" style={{ color: '#e11d48' }} />{' '}
                        {tr(lang, { es: 'Ferias FIAB', en: 'FIAB Fairs', pt: 'Feiras FIAB' })}
                      </span>
                      <span>
                        <i className="swatch dot" style={{ background: '#b45309' }} /> Decks/Ecobici
                      </span>
                    </>
                  )}
                  {layers.garages && (
                    <span>
                      <i className="swatch dot" style={{ background: '#0284c7' }} />{' '}
                      {localizeLayerChipLabel('garages', lang)}
                    </span>
                  )}
                  {layers.mapillary && (
                    <span>
                      <i className="swatch dot" style={{ background: '#f97316' }} />{' '}
                      {localizeLayerChipLabel('mapillary', lang)}
                    </span>
                  )}
                  {layers.ochavas && (
                    <span>
                      <LayerSwatch chip="ochavas" /> {localizeLayerChipLabel('ochavas', lang)}
                    </span>
                  )}
                  {layers.driveways && (
                    <span>
                      <LayerSwatch chip="driveways" /> {localizeLayerChipLabel('driveways', lang)}
                    </span>
                  )}
                  {layers.reservas5m && (
                    <span>
                      <LayerSwatch chip="reservas5m" /> {localizeLayerChipLabel('reservas5m', lang)}
                    </span>
                  )}
                  {appSettings.nearbyEnabled && (
                    <span>
                      <i className="swatch dashed" style={{ color: '#0ea5e9' }} />{' '}
                      {tr(lang, { es: 'Radio', en: 'Radius', pt: 'Raio' })} ≤{' '}
                      {fmtRadiusShort(appSettings.nearbyRadiusMeters)}
                    </span>
                  )}
                  {residentMibaCenter && (
                    <span>
                      <i className="swatch dashed" style={{ color: '#10b981' }} />{' '}
                      {tr(lang, { es: 'Residente MiBA 300 m', en: 'MiBA Resident 300m', pt: 'Residente MiBA 300 m' })}
                    </span>
                  )}
                  {layers.community && (
                    <span>
                      <i className="swatch dot" style={{ background: '#e11d48', border: '1.5px solid #fef08a' }} />{' '}
                      {localizeLayerChipLabel('community', lang)}
                    </span>
                  )}
                  {layers.delitoAutomotor && (
                    <span>
                      <LayerSwatch chip="delitoAutomotor" /> {localizeLayerChipLabel('delitoAutomotor', lang)} (
                      {isNightTime
                        ? tr(lang, { es: 'noche 20–05 h', en: 'night 8pm–5am', pt: 'noite 20h–05h' })
                        : tr(lang, { es: 'día 06–19 h', en: 'day 6am–7pm', pt: 'dia 06h–19h' })}
                      )
                    </span>
                  )}
                  {layers.riesgoHidrico && (
                    <span>
                      <LayerSwatch chip="riesgoHidrico" /> {localizeLayerChipLabel('riesgoHidrico', lang)}
                    </span>
                  )}
                  {layers.cortesTransito && (
                    <span>
                      <LayerSwatch chip="cortesTransito" /> {localizeLayerChipLabel('cortesTransito', lang)}
                    </span>
                  )}
                  {layers.contenedores && (
                    <span>
                      <LayerSwatch chip="contenedores" /> {localizeLayerChipLabel('contenedores', lang)}
                    </span>
                  )}
                  {layers.playasPublicas && (
                    <span>
                      <LayerSwatch chip="playasPublicas" /> {localizeLayerChipLabel('playasPublicas', lang)}
                    </span>
                  )}
                  {layers.camarasControl && (
                    <span>
                      <LayerSwatch chip="camarasControl" /> {localizeLayerChipLabel('camarasControl', lang)}
                    </span>
                  )}
                  {layers.cargadoresEv && (
                    <span>
                      <LayerSwatch chip="cargadoresEv" /> {localizeLayerChipLabel('cargadoresEv', lang)}
                    </span>
                  )}
                  {layers.arboladoRiesgo && (
                    <span>
                      <LayerSwatch chip="arboladoRiesgo" /> {localizeLayerChipLabel('arboladoRiesgo', lang)}
                    </span>
                  )}
                  {layers.estadiosAcarreo && (
                    <span>
                      <LayerSwatch chip="estadiosAcarreo" /> {localizeLayerChipLabel('estadiosAcarreo', lang)}
                    </span>
                  )}
                </>
              )}
            </div>
          )}
        </div>

        {/* Right / Bottom Sheet Side Panel */}
        <aside className={`side-panel ${drawerCollapsed ? 'collapsed' : ''}`}>
          <div className="mobile-drawer-toggle">
            <button
              type="button"
              className="btn chip"
              onClick={() => setDrawerCollapsed((c) => !c)}
            >
              {drawerCollapsed ? <ChevronUp size={14} /> : <ChevronDown size={14} />}
              {drawerCollapsed
                ? tr(lang, { es: 'Ver detalles y Blinkay', en: 'Show details & Blinkay', pt: 'Ver detalhes e Blinkay' })
                : tr(lang, { es: 'Ocultar panel', en: 'Hide panel', pt: 'Ocultar painel' })}
            </button>
          </div>

          {/* Active Parked Car Card */}
          {activeSession && (
            <div className="card" style={{ borderColor: 'rgba(255,0,128,0.55)', background: 'rgba(255,0,128,0.06)' }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
                <strong style={{ fontSize: 13, display: 'flex', alignItems: 'center', gap: 6 }}>
                  <Car size={15} color="#ff0080" /> {t(lang, 'parkedCarFallback')}
                </strong>
                <div style={{ display: 'flex', gap: 4, flexWrap: 'wrap' }}>
                  <button
                    type="button"
                    className="btn chip"
                    onClick={() => mapHandleRef.current?.flyTo(activeSession.lng, activeSession.lat, 17)}
                  >
                    <MapPin size={12} /> {t(lang, 'goToMyCar')}
                  </button>
                  <button
                    type="button"
                    className="btn chip primary"
                    disabled={routeLoading}
                    onClick={() =>
                      void handleCalculateRoute(
                        { lng: activeSession.lng, lat: activeSession.lat },
                        formatCabaAddress(activeSession.street, activeSession.altura) || t(lang, 'parkedCarLabel'),
                        'walking',
                        true,
                      )
                    }
                    title={t(lang, 'routeWalkToCarBtn')}
                  >
                    <Footprints size={12} /> {t(lang, 'routeWalkToCarBtn')}
                  </button>
                  <button
                    type="button"
                    className="btn chip"
                    onClick={handleEditActiveSession}
                    title={t(lang, 'editAlarmBtn')}
                  >
                    <BellRing size={12} /> {t(lang, 'editAlarmBtn')}
                  </button>
                  <button
                    type="button"
                    className="btn chip danger"
                    onClick={async () => {
                      const addrLabel = `${activeSession.street} ${activeSession.altura}`.trim();
                      if (
                        appSettings.confirmFinishSession &&
                        typeof window !== 'undefined' &&
                        !window.confirm(t(lang, 'confirmFinishBody', { addr: addrLabel || 'CABA' }))
                      ) {
                        return;
                      }
                      const fb = await ensureFirebaseReady();
                      const removedId = activeSession.id;
                      await fb.clearParkingSession(removedId);
                      setSessions((prev) => prev.filter((s) => s.id !== removedId));
                      setActiveRoute((cur) => (cur?.isToParkedCar ? null : cur));
                      handleClearParkedPhoto();
                      pushToast(t(lang, 'iLeft'), t(lang, 'sessionFinishedToast'), 'info');
                    }}
                    title={t(lang, 'iLeft')}
                  >
                    <CheckCircle2 size={12} /> {t(lang, 'iLeft')}
                  </button>
                </div>
              </div>
              <div style={{ fontSize: 12, fontWeight: 600, marginTop: 4 }}>
                {activeSession.street} {activeSession.altura}
                {activeSession.barrio ? ` · ${activeSession.barrio}` : ''}
              </div>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginTop: 2 }}>
                {(() => {
                  const activeTarget = computeSessionAlarmTarget(activeSession, liveNowMs);
                  const stayDur = activeSession.plannedEndMs
                    ? fmtDuration(Math.max(15, Math.round((activeSession.plannedEndMs - activeSession.parkedAtMs) / 60_000)))
                    : `${Math.round(activeSession.stayHours * 10) / 10} h`;
                  return (
                    <>
                      {t(lang, 'parkedSince', {
                        time: fmtArtShort(activeSession.parkedAtMs, liveNowMs),
                        elapsed: stayDur,
                      })}
                      {activeTarget?.isCustomTime
                        ? ` · ${t(lang, 'customAlarmPreview', { trigger: fmtArtShort(activeTarget.triggerAtMs, liveNowMs) })}`
                        : activeTarget
                          ? ` · ${t(lang, 'alarmPreviewSub', {
                              trigger: fmtArtShort(activeTarget.triggerAtMs, liveNowMs),
                              kind: activeTarget.isRuleChange ? t(lang, 'ruleChangeKind') : t(lang, 'stayEndKind'),
                              eventTime: fmtArtHM(activeTarget.eventAtMs),
                            })}`
                          : activeSession.nextChangeMs > 0
                            ? ` · ${t(lang, 'ruleChange')}: ${fmtArtShort(activeSession.nextChangeMs, liveNowMs)}`
                            : tr(lang, { es: ' · Sin vencimiento 24 h', en: ' · No 24h expiry', pt: ' · Sem vencimento 24h' })}
                    </>
                  );
                })()}
              </div>
              {activeSession.note && (
                <div style={{ fontSize: 11, color: 'var(--accent)', fontWeight: 600, marginTop: 2 }}>
                  {t(lang, 'noteLabel')}: {activeSession.note}
                </div>
              )}
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, marginTop: 6 }}>
                {(() => {
                  const activeTarget = computeSessionAlarmTarget(activeSession, liveNowMs);
                  const icsTargetMs = activeTarget
                    ? activeTarget.isCustomTime
                      ? activeTarget.triggerAtMs
                      : activeTarget.eventAtMs
                    : activeSession.nextChangeMs;
                  if (!icsTargetMs || icsTargetMs <= 0) return null;
                  return (
                    <button
                      type="button"
                      className="btn chip"
                      onClick={() => {
                        downloadParkingReminderIcs({
                          street: activeSession.street,
                          altura: activeSession.altura,
                          barrio: activeSession.barrio,
                          targetMs: icsTargetMs,
                          leadMin: activeSession.reminderLeadMin,
                          isMetered: activeSession.rule === 5 || activeSession.rule === 6,
                          blinkayAddress: activeSession.blinkayAddress,
                          eventKind: activeTarget?.isCustomTime
                            ? 'custom_time'
                            : activeTarget?.isRuleChange
                              ? 'rule_change'
                              : activeTarget
                                ? 'stay_end'
                                : 'rule_change',
                          lang,
                        });
                        pushToast(
                          tr(lang, {
                            es: '📅 Alarma .ics descargada',
                            en: '📅 .ics calendar alarm downloaded',
                            pt: '📅 Alarme .ics baixado',
                          }),
                          tr(lang, {
                            es: `Abrí el archivo para agendar el aviso en tu calendario nativo (funciona aun con el navegador cerrado).`,
                            en: `Open the file to schedule the reminder in your calendar (works even when the browser is closed).`,
                            pt: `Abra o arquivo para agendar o lembrete no seu calendário (funciona mesmo com o navegador fechado).`,
                          }),
                          'ok',
                        );
                      }}
                    >
                      <CalendarPlus size={12} />{' '}
                      {tr(lang, { es: 'Agendar alarma (.ics)', en: 'Add calendar alarm (.ics)', pt: 'Agendar alarme (.ics)' })}
                    </button>
                  );
                })()}
                {activeSession.blinkayAddress && (
                  <button
                    type="button"
                    className="btn chip primary"
                    onClick={() =>
                      handleCopyBlinkay(
                        activeSession.blinkayAddress,
                        `${activeSession.street} ${activeSession.altura}`,
                      )
                    }
                  >
                    <CreditCard size={12} /> {t(lang, 'openBlinkay')} ({activeSession.blinkayAddress})
                  </button>
                )}
                {(appSettings.promptParkingNotePhoto || parkedPhotoDataUrl) && (
                  <label className="btn chip" style={{ cursor: 'pointer' }}>
                    📷 {t(lang, 'parkPhotoAttachBtn')}
                    <input
                      type="file"
                      accept="image/*"
                      capture="environment"
                      style={{ display: 'none' }}
                      onChange={(e) => handleSaveParkedPhoto(e.target.files?.[0] || null)}
                    />
                  </label>
                )}
                {parkedPhotoDataUrl && (
                  <button type="button" className="btn chip danger" onClick={handleClearParkedPhoto}>
                    <Trash2 size={11} /> {t(lang, 'parkPhotoClearBtn')}
                  </button>
                )}
              </div>
              {parkedPhotoDataUrl && (
                <div style={{ marginTop: 8 }}>
                  <img
                    src={parkedPhotoDataUrl}
                    alt={t(lang, 'parkPhotoSavedTag')}
                    style={{
                      width: '100%',
                      maxHeight: 150,
                      objectFit: 'cover',
                      borderRadius: 8,
                      border: '1px solid var(--border)',
                    }}
                  />
                  <div style={{ fontSize: 10.5, color: 'var(--muted)', marginTop: 3 }}>
                    {t(lang, 'parkPhotoSavedTag')}
                  </div>
                </div>
              )}
              <div style={{ marginTop: 8 }}>
                <StreetInspectBar
                  lat={activeSession.lat}
                  lng={activeSession.lng}
                  address={formatCabaAddress(activeSession.street, activeSession.altura)}
                  caption={t(lang, 'inspectCaptionCar')}
                  lang={lang}
                  coordinateFormat={appSettings.coordinateFormat}
                  preferredNavApp={appSettings.preferredNavApp}
                  onCalculateRoute={() =>
                    void handleCalculateRoute(
                      { lng: activeSession.lng, lat: activeSession.lat },
                      formatCabaAddress(activeSession.street, activeSession.altura) || t(lang, 'parkedCarLabel'),
                      'walking',
                      true,
                    )
                  }
                  routeLoading={routeLoading}
                  onCopied={handleCopiedField}
                />
              </div>
            </div>
          )}

          {/* Selection Inspector */}
          <div className="card">
            {!selected ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                <strong style={{ fontSize: 14 }}>
                  {tr(lang, {
                    es: 'Tocá cualquier cuadra del mapa',
                    en: 'Tap any street block on the map',
                    pt: 'Toque em qualquer quadra do mapa',
                  })}
                </strong>
                <p style={{ margin: 0, fontSize: 12, color: 'var(--muted)', lineHeight: 1.45 }}>
                  {tr(lang, {
                    es: 'Hacé zoom (z13+) para ver las ~50.400 veredas de CABA coloreadas según la hora oficial de Buenos Aires y tu estadía. También podés inspeccionar entornos, Área Ambiental Centro, ferias FIAB, decks, Ecobici, paradas (±10 m), garajes y carteles callejeros.',
                    en: 'Zoom in (z13+) to inspect ~50,400 Buenos Aires curb segments color-coded by official ART time and your stay duration, plus schools, hospitals, bus stops (±10m), street fairs, garages, and Mapillary signs.',
                    pt: 'Aproxime o zoom (z13+) para ver ~50.400 trechos de calçada de Buenos Aires coloridos conforme o horário oficial ART e sua estadia, além de escolas, hospitais, pontos de ônibus (±10 m), feiras, garagens e placas.',
                  })}
                </p>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4 }}>
                  {[
                    { name: 'Microcentro', lng: -58.379, lat: -34.6035 },
                    { name: 'Recoleta', lng: -58.4027, lat: -34.5917 },
                    { name: 'Almagro (H. Italiano)', lng: -58.4258, lat: -34.6061 },
                    { name: 'Palermo', lng: -58.429, lat: -34.585 },
                    { name: 'Belgrano', lng: -58.4563, lat: -34.5618 },
                    { name: 'Caballito', lng: -58.4426, lat: -34.6186 },
                  ].map((s) => (
                    <button
                      key={s.name}
                      type="button"
                      className="btn chip"
                      onClick={() => mapHandleRef.current?.flyTo(s.lng, s.lat, 15.5)}
                    >
                      {s.name}
                    </button>
                  ))}
                </div>
              </div>
            ) : selected.type === 'vereda' && selectedVeredaEval ? (
              (() => {
                const p = selected.props;
                const ev = selectedVeredaEval;
                const isMed = p.rule === 5 || p.rule === 6;
                const convVal = Number(p.conv || 0);
                const blinkayAddr = selectedVeredaBlinkayAddr;
                const mibaDistMeters =
                  isMed && residentMibaCenter
                    ? Math.round(
                        haversineMeters(
                          selected.lngLat[1],
                          selected.lngLat[0],
                          residentMibaCenter.lat,
                          residentMibaCenter.lng,
                        ),
                      )
                    : null;
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {p.lado === 'I'
                            ? t(lang, 'veredaLeft')
                            : p.lado === 'D'
                              ? t(lang, 'veredaRight')
                              : t(lang, 'veredaGeneric')}
                        </strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {[formatCabaAddress(p.calle, p.alt) || 'CABA', formatCabaBarrio(p.barrio) || 'CABA']
                            .filter(Boolean)
                            .join(' · ')}
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>

                    <div
                      style={{
                        borderRadius: 10,
                        padding: 10,
                        border: `1px solid ${ev.color}`,
                        background: `${ev.color}18`,
                      }}
                    >
                      <div style={{ fontWeight: 700, fontSize: 12, color: ev.color }}>
                        {localizeParkingText(ev.headline, lang)}
                      </div>
                      <div style={{ fontSize: 11, marginTop: 4, lineHeight: 1.4 }}>
                        {localizeParkingText(ev.detail, lang)}
                      </div>
                    </div>

                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                      <button
                        type="button"
                        className="btn primary"
                        disabled={savingParking}
                        onClick={() =>
                          handleParkHere({
                            props: p,
                            lngLat: selected.lngLat,
                            contextAlerts: selected.contextAlerts,
                          })
                        }
                      >
                        <Car size={13} /> {savingParking ? t(lang, 'loading') : t(lang, 'parkHere')}
                      </button>
                      {isMed && (
                        <button
                          type="button"
                          className="btn"
                          onClick={() => handleCopyBlinkay(blinkayAddr, `${p.calle} ${p.alt}`)}
                        >
                          <CreditCard size={13} /> Blinkay: {blinkayAddr}
                        </button>
                      )}
                      <button
                        type="button"
                        className="btn"
                        disabled={!user}
                        title={
                          user
                            ? t(lang, 'reportSignTooltip')
                            : tr(lang, {
                                es: 'Iniciá sesión con Google para reportar carteles',
                                en: 'Sign in with Google to report signs',
                                pt: 'Entre com o Google para relatar placas',
                              })
                        }
                        onClick={() => {
                          if (!user) return;
                          setReportDraft({
                            lat: selected.lngLat[1],
                            lng: selected.lngLat[0],
                            street: p.calle,
                            altura: p.alt,
                            lado: p.lado,
                            barrio: p.barrio,
                          });
                        }}
                      >
                        {user ? <Flag size={13} /> : <Lock size={12} />}{' '}
                        {user
                          ? t(lang, 'reportSignTooltip')
                          : tr(lang, {
                              es: 'Iniciá sesión para reportar',
                              en: 'Sign in to report',
                              pt: 'Entre para relatar',
                            })}
                      </button>
                    </div>

                    {appSettings.applyVehicleProfileToMap && appSettings.vehicleProfile !== 'car' && (
                      <div
                        style={{
                          borderRadius: 9,
                          padding: '6px 9px',
                          border: '1px solid rgba(16, 185, 129, 0.35)',
                          background: 'rgba(16, 185, 129, 0.08)',
                          fontSize: 11,
                          lineHeight: 1.4,
                        }}
                      >
                        {appSettings.vehicleProfile === 'moto'
                          ? t(lang, 'vehicleTipMoto')
                          : t(lang, 'vehicleTipUtility')}
                      </div>
                    )}

                    {isMed && appSettings.preferFreeOverMetered && medWindow.activeMins > 0 && !(mibaDistMeters !== null && mibaDistMeters <= 300) && (
                      <div
                        style={{
                          borderRadius: 9,
                          padding: '6px 9px',
                          border: '1px solid rgba(14, 165, 233, 0.4)',
                          background: 'rgba(14, 165, 233, 0.09)',
                          fontSize: 11,
                          lineHeight: 1.4,
                        }}
                      >
                        💡 {t(lang, 'preferFreeSub')}
                      </div>
                    )}

                    {isMed &&
                      appSettings.blinkayBudgetAlertEnabled &&
                      !(mibaDistMeters !== null && mibaDistMeters <= 300) &&
                      (p.tar === 'progresiva' ? blinkayCost.progresiva : blinkayCost.simple) >
                        appSettings.blinkayMaxBudgetArs && (
                        <div
                          style={{
                            borderRadius: 9,
                            padding: '6px 9px',
                            border: '1px solid rgba(245, 158, 11, 0.55)',
                            background: 'rgba(245, 158, 11, 0.12)',
                            fontSize: 11,
                            lineHeight: 1.4,
                            color: '#d97706',
                            fontWeight: 600,
                          }}
                        >
                          ⚠{' '}
                          {t(lang, 'blinkayBudgetExceededWarn', {
                            max: appSettings.blinkayMaxBudgetArs.toLocaleString('es-AR'),
                          })}
                        </div>
                      )}

                    {appSettings.avoidNightCrimeZones && isNightTime && (
                      <div
                        style={{
                          borderRadius: 9,
                          padding: '6px 9px',
                          border: '1px solid rgba(225, 29, 72, 0.35)',
                          background: 'rgba(225, 29, 72, 0.08)',
                          fontSize: 11,
                          lineHeight: 1.4,
                        }}
                      >
                        🌙 {t(lang, 'avoidNightCrimeTitle')}: {t(lang, 'avoidNightCrimeSub')}
                      </div>
                    )}

                    <div>
                      <div className="kv-row">
                        <span>{t(lang, 'baseRuleLabel')}</span>
                        <strong>{localizeRuleLabel(p.rule, lang)}</strong>
                      </div>
                      {!p.alt && (
                        <div className="kv-row">
                          <span>GCBA</span>
                          <strong>{t(lang, 'noHouseNumbers')}</strong>
                        </div>
                      )}
                      {convVal > 0 && (
                        <div className="kv-row">
                          <span>{tr(lang, { es: 'Tipo de vía', en: 'Street type', pt: 'Tipo de via' })}</span>
                          <strong style={{ color: '#a855f7' }}>
                            {localizeParkingText(
                              convVal === 2
                                ? 'Calle peatonal (Art. 7.1.9 inc. a)'
                                : convVal === 3
                                  ? 'Calle de convivencia · solo dársenas demarcadas'
                                  : 'Calle de convivencia (prohib. 24 h salvo dársenas)',
                              lang,
                            )}
                          </strong>
                        </div>
                      )}
                      <div className="kv-row">
                        <span>{t(lang, 'busStopLabel')}</span>
                        <strong style={{ color: p.bus > 0 ? '#e11d48' : undefined }}>
                          {p.bus > 0 ? `${p.bus} (±10 m)` : '0'}
                        </strong>
                      </div>
                      <div className="kv-row">
                        <span>{t(lang, 'specialBayLabel')}</span>
                        <strong>
                          {p.caj} · {p.mnp} / {p.mcic}
                        </strong>
                      </div>
                      {p.mcnf === 2 && (
                        <div className="kv-row">
                          <span style={{ color: '#f97316', fontWeight: 600 }}>⚠ {t(lang, 'mapillaryAlertLabel')}</span>
                          <strong style={{ color: '#f97316' }}>Mapillary</strong>
                        </div>
                      )}
                    </div>

                    {isMed && (
                      <div
                        style={{
                          borderRadius: 9,
                          padding: '7px 10px',
                          border:
                            mibaDistMeters !== null && mibaDistMeters <= 300
                              ? '1px solid rgba(16, 185, 129, 0.45)'
                              : '1px solid rgba(59, 130, 246, 0.35)',
                          background:
                            mibaDistMeters !== null && mibaDistMeters <= 300
                              ? 'rgba(16, 185, 129, 0.10)'
                              : 'rgba(59, 130, 246, 0.08)',
                          fontSize: 11,
                          lineHeight: 1.4,
                        }}
                      >
                        <strong>{t(lang, 'residentsMibaLabel')}:</strong>{' '}
                        {mibaDistMeters !== null
                          ? mibaDistMeters <= 300
                            ? t(lang, 'residentsMibaInside', { dist: mibaDistMeters })
                            : t(lang, 'residentsMibaOutside', { dist: mibaDistMeters })
                          : t(lang, 'residentsMibaDefault')}{' '}
                        <a
                          href="https://buenosaires.gob.ar/movilidad-e-infraestructura/movilidad/estacionamiento/beneficio-para-residentes"
                          target="_blank"
                          rel="noopener noreferrer"
                          style={{ color: 'var(--accent)', fontWeight: 600 }}
                        >
                          GCBA ↗
                        </a>
                      </div>
                    )}

                    {selected.contextAlerts && selected.contextAlerts.length > 0 && (
                      <div
                        style={{
                          borderRadius: 9,
                          padding: '8px 10px',
                          border: '1px solid rgba(245, 158, 11, 0.5)',
                          background: 'rgba(245, 158, 11, 0.10)',
                          display: 'flex',
                          flexDirection: 'column',
                          gap: 4,
                        }}
                      >
                        <strong style={{ fontSize: 11, color: '#d97706' }}>
                          {tr(lang, {
                            es: '⚠ Restricciones cercanas en esta cuadra/zona',
                            en: '⚠ Nearby restrictions on this block/area',
                            pt: '⚠ Restrições próximas nesta quadra/região',
                          })}
                        </strong>
                        {selected.contextAlerts.map((msg) => (
                          <div key={msg} style={{ fontSize: 11, lineHeight: 1.35 }}>
                            • {localizeParkingText(msg, lang)}
                          </div>
                        ))}
                      </div>
                    )}

                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={[formatCabaAddress(p.calle, p.alt), formatCabaBarrio(p.barrio)].filter(Boolean).join(' · ')}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      preferredNavApp={appSettings.preferredNavApp}
                      showMapillaryAttribution={p.mnp > 0 || p.mcic > 0}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'bus' ? (
              (() => {
                const bp = selected.props;
                const verifKey = bp.verif || 'gcba_2019';
                const vMeta = BUS_VERIF_META[verifKey] || BUS_VERIF_META.gcba_2019;
                const mlyYr = Number(bp.mly_yr || 0);
                const osmYr = Number(bp.osm_yr || 0);
                const sourcesList: string[] = [];
                if (bp.src !== 'osm') sourcesList.push('GCBA (08/08/2019)');
                if (mlyYr > 0) sourcesList.push(`Mapillary (${mlyYr})`);
                if (osmYr > 0) sourcesList.push(`OSM (${osmYr})`);
                else if (bp.src === 'osm') sourcesList.push('OSM');
                const busFormattedAddr = [
                  formatCabaAddress(bp.calle, bp.altura),
                  formatCabaBarrio(bp.barrio),
                ]
                  .filter(Boolean)
                  .join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {tr(lang, {
                            es: 'Parada de colectivo (±10 m)',
                            en: 'Bus stop (±10 m)',
                            pt: 'Ponto de ônibus (±10 m)',
                          })}
                        </strong>
                        {busFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{busFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className="badge danger">
                        {localizeParkingText('PROHIBIDO ESTACIONAR 24 h (Art. 7.1.9)', lang)}
                      </span>
                      <span className={`badge ${vMeta.badgeClass}`}>{vMeta.label}</span>
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Líneas', en: 'Bus lines', pt: 'Linhas' })}</span>
                      <strong>{bp.lineas || tr(lang, { es: 'Sin detalle', en: 'Not listed', pt: 'Sem detalhes' })}</strong>
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Corroboración', en: 'Verification', pt: 'Verificação' })}</span>
                      <strong>{sourcesList.join(' · ') || 'GCBA (08/08/2019)'}</strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {vMeta.detail}
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={busFormattedAddr}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      showMapillaryAttribution
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'garage' ? (
              (() => {
                const garageTitle = formatGarageTitle(
                  selected.props.nombre,
                  selected.props.dir,
                  selected.props.tipo,
                );
                const garageFormattedAddr = [
                  formatCabaAddress(selected.props.dir),
                  formatCabaBarrio(selected.props.barrio),
                ]
                  .filter(Boolean)
                  .join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{garageTitle}</strong>
                        {garageFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{garageFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div className="badge info">Estacionamiento Pago (Off-street)</div>
                    <div className="kv-row">
                      <span>Tipo</span>
                      <strong>{selected.props.tipo.replace(/\bGarage\b/gi, 'Garaje')}</strong>
                    </div>
                    {selected.props.horas && (
                      <div className="kv-row">
                        <span>Horario</span>
                        <strong>{selected.props.horas}</strong>
                      </div>
                    )}
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={garageFormattedAddr || garageTitle}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'cajon' ? (
              (() => {
                const cajonTitle =
                  selected.props.kind === 'carga_descarga'
                    ? 'Cajón Azul (Carga y Descarga)'
                    : selected.props.kind === 'parada_taxi'
                      ? 'Parada de Taxis'
                      : 'Cajón Exclusivo Motos';
                const cajonFormattedAddr = [
                  resolveCajonAddress(selected.props.label, selected.props.calle),
                  formatCabaBarrio(selected.props.barrio),
                ]
                  .filter(Boolean)
                  .join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{cajonTitle}</strong>
                        {cajonFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{cajonFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    {selected.props.kind === 'carga_descarga' ? (
                      <div
                        className={`badge ${
                          cajWindow.nowActive ? 'danger' : cajWindow.crossesIntoActive ? 'warn' : 'temp'
                        }`}
                      >
                        {cajWindow.nowActive
                          ? 'RESERVADO CARGA AHORA'
                          : cajWindow.crossesIntoActive && cajWindow.firstOnMs
                            ? `⚠ LIBRE AHORA · RESERVADO DESDE ${fmtArtShort(cajWindow.firstOnMs, liveNowMs)}`
                            : `⏱ LIBRE TEMPORAL (hasta ${cajWindow.nextOnMs ? fmtArtShort(cajWindow.nextOnMs, liveNowMs) : '08:00'})`}
                      </div>
                    ) : (
                      <div className="badge danger">RESERVADO 24 h</div>
                    )}
                    <div className="kv-row">
                      <span>Horario</span>
                      <strong>{selected.props.horario}</strong>
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={cajonFormattedAddr}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'entorno' ? (
              (() => {
                const ep = selected.props;
                const meta = ENTORNO_META[ep.kind] || ENTORNO_META.escuela;
                const entornoTitle =
                  ep.kind === 'paso_nivel'
                    ? 'Paso ferroviario a nivel'
                    : ep.nombre
                      ? formatCabaPlaceName(ep.nombre)
                      : meta.title;
                const entornoFormattedAddr = [
                  formatCabaAddress(ep.dir),
                  formatCabaBarrio(ep.barrio),
                ]
                  .filter(Boolean)
                  .join(' · ');
                const win =
                  ep.sched === 'school'
                    ? schoolWindow
                    : ep.sched === 'banco'
                      ? bancoWindow
                      : ep.sched === 'embajada'
                        ? embajadaWindow
                        : null;
                let badgeClass = 'danger';
                let badgeTxt =
                  ep.sched === '24h_ns'
                    ? 'PROHIBIDO ESTACIONAR Y DETENERSE 24 h'
                    : ep.sched === '24h_nc'
                      ? 'PROHIBIDO 24 h (SIN CARTEL)'
                      : `PROHIBIDO 24 h (±${ep.rad || 10} m)`;
                if (win) {
                  if (win.nowActive) {
                    badgeClass = 'danger';
                    badgeTxt =
                      ep.kind === 'escuela'
                        ? 'HORARIO ESCOLAR ACTIVO'
                        : ep.kind === 'banco'
                          ? 'HORARIO BANCARIO ACTIVO (10–15 h)'
                          : 'HORARIO DE ATENCIÓN ACTIVO';
                  } else if (win.crossesIntoActive && win.firstOnMs) {
                    badgeClass = 'warn';
                    badgeTxt = `⚠ RESTRICCIÓN ARRANCA ${fmtArtShort(win.firstOnMs, liveNowMs)}`;
                  } else {
                    badgeClass = 'temp';
                    badgeTxt = `⏱ FUERA DE HORARIO${win.nextOnMs ? ` (próx. ${fmtArtShort(win.nextOnMs, liveNowMs)})` : ''}`;
                  }
                }
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{entornoTitle}</strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {entornoFormattedAddr || meta.title}
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className={`badge ${badgeClass}`}>{badgeTxt}</span>
                      {meta.noSignRequired && <span className="badge warn">No requiere cartel</span>}
                      {ep.kind === 'escuela' && Number(ep.mly) === 1 && (
                        <span className="badge warn">Cartel prohibido en Mapillary (posible Sube y Baja)</span>
                      )}
                    </div>
                    <div className="kv-row">
                      <span>Categoría</span>
                      <strong>{meta.title}</strong>
                    </div>
                    {ep.sub && (
                      <div className="kv-row">
                        <span>Detalle</span>
                        <strong>{ep.sub}</strong>
                      </div>
                    )}
                    <div className="kv-row">
                      <span>Horario de referencia</span>
                      <strong>{meta.scheduleLabel}</strong>
                    </div>
                    <div className="kv-row">
                      <span>Normativa</span>
                      <strong>{meta.law}</strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>{meta.note}</div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={entornoFormattedAddr || entornoTitle}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      showMapillaryAttribution={ep.kind === 'escuela' && Number(ep.mly) === 1}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'zona_restringida' ? (
              (() => {
                const zonaParts = (selected.props.nombre || '')
                  .split(/\s*·\s*/)
                  .map((s) => s.trim())
                  .filter(Boolean);
                const zonaTitle = zonaParts[0] || 'Zona restringida';
                const zonaSub = zonaParts.length > 1 ? zonaParts.slice(1).join(' · ') : selected.props.ley;
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{zonaTitle}</strong>
                        {zonaSub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{zonaSub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className="badge info">LIBRE CIRCULACIÓN TEMPORAL VIGENTE</span>
                      <span
                        className={`badge ${
                          centroWindow.nowActive ? 'warn' : centroWindow.crossesIntoActive ? 'warn' : 'ok'
                        }`}
                      >
                        {centroWindow.nowActive
                          ? tr(lang, {
                              es: `Franja Ley 5.786 activa${centroWindow.firstOffMs ? ` (hasta ${fmtArtHM(centroWindow.firstOffMs)})` : ''}`,
                              en: `Law 5,786 window active${centroWindow.firstOffMs ? ` (until ${fmtArtHM(centroWindow.firstOffMs)})` : ''}`,
                              pt: `Faixa Lei 5.786 ativa${centroWindow.firstOffMs ? ` (até ${fmtArtHM(centroWindow.firstOffMs)})` : ''}`,
                            })
                          : centroWindow.crossesIntoActive && centroWindow.firstOnMs
                            ? tr(lang, {
                                es: `Franja Ley 5.786 desde ${fmtArtShort(centroWindow.firstOnMs, liveNowMs, 'es')}`,
                                en: `Law 5,786 window from ${fmtArtShort(centroWindow.firstOnMs, liveNowMs, 'en')}`,
                                pt: `Faixa Lei 5.786 desde ${fmtArtShort(centroWindow.firstOnMs, liveNowMs, 'pt')}`,
                              })
                            : tr(lang, {
                                es: `Fuera de franja 11–16 h${centroWindow.nextOnMs ? ` (próx. ${fmtArtShort(centroWindow.nextOnMs, liveNowMs, 'es')})` : ''}`,
                                en: `Outside 11–16 h window${centroWindow.nextOnMs ? ` (next ${fmtArtShort(centroWindow.nextOnMs, liveNowMs, 'en')})` : ''}`,
                                pt: `Fora da faixa 11–16 h${centroWindow.nextOnMs ? ` (próx. ${fmtArtShort(centroWindow.nextOnMs, liveNowMs, 'pt')})` : ''}`,
                              })}
                      </span>
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Horario legal (Ley 5.786)', en: 'Legal hours (Law 5,786)', pt: 'Horário legal (Lei 5.786)' })}</span>
                      <strong>{selected.props.horario}</strong>
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Estado actual GCBA', en: 'Current GCBA status', pt: 'Status atual GCBA' })}</span>
                      <strong>{tr(lang, { es: 'Sin restricción de ingreso (REBAC suspendido)', en: 'No entry restriction (REBAC suspended)', pt: 'Sem restrição de entrada (REBAC suspenso)' })}</strong>
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Normativa', en: 'Regulation', pt: 'Normativa' })}</span>
                      <strong>{selected.props.ley}</strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {tr(lang, {
                        es: 'Por Ley 5.786, las calles internas del polígono requieren permiso REBAC de 11 a 16 h (gratuito para residentes con cochera; no habilita a estacionar en calle). Sin embargo, el GCBA mantiene actualmente la libre circulación sin trámite vigente. Las avenidas pasantes (Corrientes, Córdoba, 9 de Julio, Av. de Mayo, Diagonales) siempre están habilitadas.',
                        en: 'Under Law 5,786, inner streets require a REBAC permit from 11:00 to 16:00 (free for residents with a garage; does not permit street parking). However, GCBA currently allows free circulation without an active permit. Through-avenues (Corrientes, Córdoba, 9 de Julio, Av. de Mayo, Diagonales) are always open.',
                        pt: 'Pela Lei 5.786, as ruas internas exigem permissão REBAC das 11h às 16h (gratuita para moradores com garagem; não autoriza estacionar na rua). Porém, o GCBA mantém atualmente a livre circulação sem trâmite vigente. As avenidas passantes (Corrientes, Córdoba, 9 de Julio, Av. de Mayo, Diagonales) ficam sempre liberadas.',
                      })}{' '}
                      <a
                        href="https://buenosaires.gob.ar/tramites/permiso-de-ingreso-las-areas-peatonales"
                        target="_blank"
                        rel="noopener noreferrer"
                        style={{ color: 'var(--accent)', fontWeight: 600 }}
                      >
                        {tr(lang, { es: 'Ver aviso GCBA ↗', en: 'GCBA notice ↗', pt: 'Ver aviso GCBA ↗' })}
                      </a>
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={zonaSub || zonaTitle}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'via_restringida' ? (
              (() => {
                const vp = selected.props;
                const via = resolveViaTitleAndSubtitle(vp.kind, vp.nombre, vp.horario);
                const isCarril = vp.kind === 'carril_exclusivo';
                const badgeClass = isCarril
                  ? aveWindow.nowActive
                    ? 'danger'
                    : aveWindow.crossesIntoActive
                      ? 'warn'
                      : 'temp'
                  : 'danger';
                const badgeTxt = isCarril
                  ? aveWindow.nowActive
                    ? tr(lang, { es: 'CARRIL EXCLUSIVO ACTIVO', en: 'EXCLUSIVE LANE ACTIVE', pt: 'FAIXA EXCLUSIVA ATIVA' })
                    : aveWindow.crossesIntoActive && aveWindow.firstOnMs
                      ? tr(lang, {
                          es: `⚠ ACTIVO DESDE ${fmtArtShort(aveWindow.firstOnMs, liveNowMs, 'es')}`,
                          en: `⚠ ACTIVE FROM ${fmtArtShort(aveWindow.firstOnMs, liveNowMs, 'en')}`,
                          pt: `⚠ ATIVO DESDE ${fmtArtShort(aveWindow.firstOnMs, liveNowMs, 'pt')}`,
                        })
                      : tr(lang, { es: '⏱ FUERA DE FRANJA HÁBIL', en: '⏱ OUTSIDE WEEKDAY HOURS', pt: '⏱ FORA DO HORÁRIO ÚTIL' })
                  : vp.kind === 'puente_tunel'
                    ? tr(lang, { es: 'PROHIBIDO ESTACIONAR Y DETENERSE 24 h', en: 'NO PARKING OR STOPPING 24 h', pt: 'PROIBIDO ESTACIONAR E PARAR 24 h' })
                    : tr(lang, { es: 'PROHIBIDO 24 h AMBAS ACERAS (SALVO DÁRSENAS)', en: 'NO PARKING 24 h BOTH SIDES (EXCEPT BAYS)', pt: 'PROIBIDO 24 h AMBOS OS LADOS (SALVO BAIAS)' });
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{via.title}</strong>
                        {via.subtitle && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{via.subtitle}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div className={`badge ${badgeClass}`}>{badgeTxt}</div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Régimen', en: 'Rule', pt: 'Regra' })}</span>
                      <strong>{vp.horario}</strong>
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Normativa', en: 'Regulation', pt: 'Normativa' })}</span>
                      <strong>{vp.ley}</strong>
                    </div>
                    {vp.kind === 'convivencia' && (
                      <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                        {tr(lang, {
                          es: 'En calles de convivencia está prohibido estacionar las 24 h sobre la calzada (sin cartel), salvo en dársenas expresamente demarcadas. En calles peatonales no se permite circular ni estacionar.',
                          en: 'On shared-priority streets, curbside parking is prohibited 24/7 (even without signs), except in explicitly marked bays. Driving and parking are prohibited on pedestrian streets.',
                          pt: 'Em ruas de convivência é proibido estacionar 24 h na pista (mesmo sem placa), salvo em baias demarcadas. Em ruas de pedestres não é permitido circular nem estacionar.',
                        })}
                      </div>
                    )}
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={via.subtitle || via.title}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'extra_urbano' ? (
              (() => {
                const xp = selected.props;
                const isFeria = xp.kind === 'feria';
                const formattedExtraName = formatCabaPlaceName(xp.nombre);
                const extraTitle = isFeria
                  ? formattedExtraName
                    ? formattedExtraName.toLowerCase().includes('feria')
                      ? formattedExtraName
                      : `${tr(lang, { es: 'Feria Barrial', en: 'Street Market', pt: 'Feira de Bairro' })} · ${formattedExtraName}`
                    : tr(lang, { es: 'Feria Barrial FIAB', en: 'FIAB Street Market', pt: 'Feira de Bairro FIAB' })
                  : formattedExtraName ||
                    (xp.kind === 'deck'
                      ? tr(lang, { es: 'Deck gastronómico en calzada', en: 'Curbside dining deck', pt: 'Deck gastronômico na via' })
                      : tr(lang, { es: 'Estación Ecobici en calzada', en: 'Curbside Ecobici station', pt: 'Estação Ecobici na via' }));
                const extraFormattedAddr = [
                  formatCabaAddress(xp.dir),
                  formatCabaBarrio(xp.barrio),
                ]
                  .filter(Boolean)
                  .join(' · ');
                const feriaDow = typeof xp.dow === 'number' ? xp.dow : Number(xp.dow ?? -1);
                const feriaH0 = typeof xp.h0 === 'number' ? xp.h0 : Number(xp.h0 ?? 480);
                const feriaH1 = typeof xp.h1 === 'number' ? xp.h1 : Number(xp.h1 ?? 840);
                const feriaDayLabel = isFeria
                  ? formatFeriaWeeklyDay(feriaDow, xp.dia, lang)
                  : xp.dia || '';
                const feriaScheduleLabel = isFeria
                  ? formatFeriaWeeklySchedule({
                      dow: feriaDow,
                      h0: feriaH0,
                      h1: feriaH1,
                      dia: xp.dia,
                      horario: xp.horario,
                      lang,
                    })
                  : xp.horario;
                const fWin = isFeria
                  ? evalFeriaWindow(feriaDow, feriaH0, feriaH1, evalStartMs, stayHours)
                  : null;
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{extraTitle}</strong>
                        {extraFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{extraFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    {isFeria && fWin ? (
                      <div
                        className={`badge ${
                          fWin.nowActive ? 'danger' : fWin.crossesIntoActive ? 'warn' : 'ok'
                        }`}
                      >
                        {fWin.nowActive
                          ? tr(lang, {
                              es: `FERIA ACTIVA AHORA${fWin.firstOffMs ? ` (hasta ${fmtArtHM(fWin.firstOffMs)})` : ''}`,
                              en: `MARKET ACTIVE NOW${fWin.firstOffMs ? ` (until ${fmtArtHM(fWin.firstOffMs)})` : ''}`,
                              pt: `FEIRA ATIVA AGORA${fWin.firstOffMs ? ` (até ${fmtArtHM(fWin.firstOffMs)})` : ''}`,
                            })
                          : fWin.crossesIntoActive && fWin.firstOnMs
                            ? tr(lang, {
                                es: `⚠ FERIA ARRANCA EN TU ESTADÍA (${fmtArtShort(fWin.firstOnMs, liveNowMs, 'es')})`,
                                en: `⚠ MARKET STARTS DURING STAY (${fmtArtShort(fWin.firstOnMs, liveNowMs, 'en')})`,
                                pt: `⚠ FEIRA COMEÇA NA ESTADIA (${fmtArtShort(fWin.firstOnMs, liveNowMs, 'pt')})`,
                              })
                            : tr(lang, {
                                es: `✓ Sin feria en tu ventana (${feriaDayLabel})`,
                                en: `✓ No market during your stay (${feriaDayLabel})`,
                                pt: `✓ Sem feira na sua janela (${feriaDayLabel})`,
                              })}
                      </div>
                    ) : (
                      <div className="badge warn">
                        {xp.kind === 'deck'
                          ? tr(lang, { es: 'CALZADA OCUPADA POR DECK', en: 'CURB OCCUPIED BY DINING DECK', pt: 'VIA OCUPADA POR DECK' })
                          : tr(lang, { es: 'DÁRSENA ECOBICI EN CALZADA', en: 'CURBSIDE ECOBICI DOCK', pt: 'ESTAÇÃO ECOBICI NA VIA' })}
                      </div>
                    )}
                    <div className="kv-row">
                      <span>Horario / Uso</span>
                      <strong>{feriaScheduleLabel}</strong>
                    </div>
                    {xp.cap && (
                      <div className="kv-row">
                        <span>Capacidad</span>
                        <strong>{xp.cap}</strong>
                      </div>
                    )}
                    {isFeria && (
                      <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                        Atención si estacionás la noche anterior: los puestos comienzan a armar temprano el día de feria y el GCBA remueve autos en el sector demarcado.
                      </div>
                    )}
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={extraFormattedAddr || extraTitle}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'mapillary' ? (
              (() => {
                const mp = selected.props;
                const mlyFormattedAddr = [
                  formatCabaAddress(mp.calle, mp.altura),
                  formatCabaBarrio(mp.barrio),
                ]
                  .filter(Boolean)
                  .join(' · ');
                const hasTimePlate = mp.tp === 1 || mp.cat === 'no_parking_time';
                const hasTowPlate = mp.tw === 1;
                const schedHintText =
                  mp.sh === 'ave_7_21'
                    ? t(lang, 'mlySchedHintAve')
                    : mp.sh === 'med_8_20'
                      ? t(lang, 'mlySchedHintMed')
                      : mp.sh === 'prohib_24h'
                        ? t(lang, 'mlySchedHint24h')
                        : hasTimePlate
                          ? t(lang, 'mlySchedHintCheck')
                          : '';
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {hasTimePlate
                            ? t(lang, 'mlyTimePlateTitle')
                            : localizeParkingText(
                                `Cartel en calle · ${MLY_LABELS[mp.cat] || 'Cartel detectado'}`,
                                lang,
                              )}
                        </strong>
                        {mlyFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{mlyFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    {(hasTimePlate || hasTowPlate) && (
                      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                        {hasTimePlate && <span className="badge warn">⏱ {t(lang, 'mlyTimePlateBadge')}</span>}
                        {hasTowPlate && <span className="badge danger">🚨 {t(lang, 'mlyTowPlateBadge')}</span>}
                      </div>
                    )}
                    {schedHintText && (
                      <div
                        style={{
                          borderRadius: 9,
                          padding: '7px 10px',
                          border: '1px solid rgba(245, 158, 11, 0.45)',
                          background: 'rgba(245, 158, 11, 0.09)',
                          fontSize: 11.5,
                          lineHeight: 1.4,
                        }}
                      >
                        {schedHintText}
                      </div>
                    )}
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Año · Rumbo · Desvío', en: 'Year · Bearing · Offset', pt: 'Ano · Rumo · Desvio' })}</span>
                      <strong>
                        {mp.yr} · {mp.dir}° · {mp.ang}°
                      </strong>
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={mlyFormattedAddr}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      preferredNavApp={appSettings.preferredNavApp}
                      showMapillaryAttribution
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'report' ? (
              (() => {
                const r = selected.report;
                const vc = votesByReport[r.id] || { confirm: 0, gone: 0, loading: true, loadedAtMs: 0 };
                const confirmLbl = vc.loading ? '…' : String(vc.confirm);
                const goneLbl = vc.loading ? '…' : String(vc.gone);
                const isAdminUser = Boolean(user?.email && user.email.toLowerCase() === ADMIN_EMAIL);
                const reportFormattedAddr = [
                  formatCabaAddress(r.street, r.altura),
                  formatCabaBarrio(r.barrio),
                ]
                  .filter(Boolean)
                  .join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{localizeReportCategory(r.category, lang)}</strong>
                        {reportFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{reportFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <div className="badge warn">
                      {t(lang, 'communityReportBadge', {
                        author: r.authorName,
                        sched: localizeReportSchedule(r.schedule, lang),
                      })}
                    </div>
                    <div className="kv-row">
                      <span>{t(lang, 'reportScheduleLabel')}</span>
                      <strong>{localizeReportSchedule(r.schedule, lang)}</strong>
                    </div>
                    {r.note && <p style={{ margin: 0, fontSize: 12, color: 'var(--muted)' }}>{r.note}</p>}
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center' }}>
                      {user && user.uid === r.ownerId ? (
                        <>
                          <span className="badge info">
                            {t(lang, 'yourReportBadge', { confirm: confirmLbl, gone: goneLbl })}
                          </span>
                          <button
                            type="button"
                            className="btn chip danger"
                            onClick={async () => {
                              const fb = await ensureFirebaseReady();
                              await fb.deleteSignReport(r.id);
                              setReports((prev) => {
                                const next = prev.filter((x) => x.id !== r.id);
                                fb.updateSignReportsCache(next);
                                return next;
                              });
                              setSelected(null);
                              pushToast(
                                t(lang, 'deleteReportTitle'),
                                tr(lang, {
                                  es: 'Tu reporte fue quitado del mapa.',
                                  en: 'Your report was removed from the map.',
                                  pt: 'Seu relato foi removido do mapa.',
                                }),
                                'info',
                              );
                            }}
                          >
                            <Trash2 size={12} /> {t(lang, 'delete')}
                          </button>
                        </>
                      ) : (
                        <>
                          <button
                            type="button"
                            className={`btn chip ${vc.mine === 'confirm' ? 'primary' : ''}`}
                            disabled={vc.loading}
                            onClick={() => handleVote(r.id, 'confirm')}
                          >
                            <ThumbsUp size={12} /> {t(lang, 'voteConfirmBtn', { count: confirmLbl })}
                          </button>
                          <button
                            type="button"
                            className={`btn chip ${vc.mine === 'gone' ? 'danger' : ''}`}
                            disabled={vc.loading}
                            onClick={() => handleVote(r.id, 'gone')}
                          >
                            <ThumbsDown size={12} /> {t(lang, 'voteGoneBtn', { count: goneLbl })}
                          </button>
                        </>
                      )}
                    </div>
                    {isAdminUser && user && (
                      <Suspense fallback={null}>
                        <MapillaryValidationCard
                          report={r}
                          user={user}
                          lang={lang}
                          onAdminDeleteReport={async (reportId) => {
                            try {
                              const token = await user.getIdToken();
                              const res = await fetch(`/api/admin/reports/${encodeURIComponent(reportId)}`, {
                                method: 'DELETE',
                                headers: { Authorization: `Bearer ${token}` },
                              });
                              if (!res.ok) {
                                const data = await res.json().catch(() => ({}));
                                throw new Error(data?.message || `HTTP ${res.status}`);
                              }
                              const fb = await ensureFirebaseReady();
                              setReports((prev) => {
                                const next = prev.filter((x) => x.id !== reportId);
                                fb.updateSignReportsCache(next);
                                return next;
                              });
                              setSelected(null);
                              pushToast(
                                t(lang, 'adminDeleteTitle'),
                                tr(lang, {
                                  es: 'El reporte fue eliminado tras moderación.',
                                  en: 'The report was removed after moderation.',
                                  pt: 'O relato foi removido após moderação.',
                                }),
                                'info',
                              );
                            } catch (err) {
                              pushToast(
                                t(lang, 'adminDeleteTitle'),
                                err instanceof Error
                                  ? err.message
                                  : tr(lang, {
                                      es: 'Error de moderación.',
                                      en: 'Moderation error.',
                                      pt: 'Erro de moderação.',
                                    }),
                                'danger',
                              );
                            }
                          }}
                        />
                      </Suspense>
                    )}
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={[formatCabaAddress(r.street, r.altura), formatCabaBarrio(r.barrio)]
                        .filter(Boolean)
                        .join(' · ')}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'delito_automotor' ? (
              (() => {
                const dp = selected.props;
                const activeNiv = isNightTime ? Number(dp.niv_n || dp.niv || 1) : Number(dp.niv_d || dp.niv || 1);
                const nivLabel =
                  activeNiv >= 4
                    ? tr(lang, { es: 'Incidencia muy alta', en: 'Very high incidence', pt: 'Incidência muito alta' })
                    : activeNiv === 3
                      ? tr(lang, { es: 'Incidencia alta', en: 'High incidence', pt: 'Incidência alta' })
                      : activeNiv === 2
                        ? tr(lang, { es: 'Incidencia moderada', en: 'Moderate incidence', pt: 'Incidência moderada' })
                        : tr(lang, { es: 'Incidencia baja', en: 'Low incidence', pt: 'Incidência baixa' });
                const badgeClass = activeNiv >= 4 ? 'danger' : activeNiv === 3 ? 'warn' : activeNiv === 2 ? 'warn' : 'ok';
                const barrio = formatCabaBarrio(dp.barrio);
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {tr(lang, {
                            es: 'Zona de Robo / Hurto Automotor',
                            en: 'Vehicle Theft Risk Zone',
                            pt: 'Zona de Roubo / Furto de Veículos',
                          })}
                        </strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {barrio ? `${barrio} · ` : ''}
                          {tr(lang, {
                            es: `Grilla 200 m (${dp.per || '2024–2025'})`,
                            en: `200 m grid (${dp.per || '2024–2025'})`,
                            pt: `Grade 200 m (${dp.per || '2024–2025'})`,
                          })}
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className={`badge ${badgeClass}`}>
                        {nivLabel} (
                        {isNightTime
                          ? tr(lang, { es: 'horario nocturno', en: 'nighttime', pt: 'período noturno' })
                          : tr(lang, { es: 'horario diurno', en: 'daytime', pt: 'período diurno' })}
                        )
                      </span>
                      {appSettings.avoidNightCrimeZones && isNightTime && activeNiv >= 3 && (
                        <span className="badge danger">🌙 {t(lang, 'avoidNightCrimeTitle')}</span>
                      )}
                    </div>
                    <div className="kv-row">
                      <span>
                        {tr(lang, {
                          es: `Casos totales (${dp.per || '2024–2025'})`,
                          en: `Total cases (${dp.per || '2024–2025'})`,
                          pt: `Casos totais (${dp.per || '2024–2025'})`,
                        })}
                      </span>
                      <strong>
                        {tr(lang, {
                          es: `${dp.tot} hechos`,
                          en: `${dp.tot} incidents`,
                          pt: `${dp.tot} ocorrências`,
                        })}
                      </strong>
                    </div>
                    <div className="kv-row">
                      <span>
                        {tr(lang, {
                          es: 'Día (06–19 h) / Noche (20–05 h)',
                          en: 'Day (06–19h) / Night (20–05h)',
                          pt: 'Dia (06–19h) / Noite (20–05h)',
                        })}
                      </span>
                      <strong>
                        {tr(lang, {
                          es: `${dp.dia} día · ${dp.noc} noche`,
                          en: `${dp.dia} day · ${dp.noc} night`,
                          pt: `${dp.dia} dia · ${dp.noc} noite`,
                        })}
                      </strong>
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Modalidad', en: 'Breakdown', pt: 'Modalidade' })}</span>
                      <strong>
                        {tr(lang, {
                          es: `${dp.hurto} hurtos · ${dp.robo} robos`,
                          en: `${dp.hurto} thefts · ${dp.robo} robberies`,
                          pt: `${dp.hurto} furtos · ${dp.robo} roubos`,
                        })}
                      </strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {tr(lang, {
                        es: 'Fuente oficial: Mapa del Delito GCBA (Datos Abiertos 2024–2025). Dato estadístico histórico orientativo; evitá dejar objetos a la vista.',
                        en: 'Official source: GCBA Crime Map (Open Data 2024–2025). Historical reference only; avoid leaving valuables visible.',
                        pt: 'Fonte oficial: Mapa do Delito GCBA (Dados Abertos 2024–2025). Dado estatístico histórico orientativo; evite deixar objetos à vista.',
                      })}
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={barrio || 'CABA'} lang={lang} coordinateFormat={appSettings.coordinateFormat} preferredNavApp={appSettings.preferredNavApp} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'riesgo_hidrico' ? (
              (() => {
                const rp = selected.props;
                const isCrit = rp.kind === 'sector_critico';
                const customRainAlert =
                  appSettings.weatherRainAlertEnabled &&
                  Boolean(
                    climaSnapshot?.ok &&
                      (climaSnapshot.rainAlert ||
                        climaSnapshot.maxRain6h >= appSettings.weatherRainMinMm ||
                        climaSnapshot.rainMm >= appSettings.weatherRainMinMm),
                  );
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {rp.nombre || tr(lang, { es: 'Zona de Riesgo Hídrico', en: 'Flood Risk Zone', pt: 'Zona de Risco Hídrico' })}
                        </strong>
                        {rp.comuna && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                            {tr(lang, {
                              es: `Comuna ${rp.comuna} · CABA`,
                              en: `District ${rp.comuna} · CABA`,
                              pt: `Comuna ${rp.comuna} · CABA`,
                            })}
                          </div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className={`badge ${isCrit ? 'danger' : 'warn'}`}>
                        {isCrit
                          ? tr(lang, { es: 'Sector crítico de anegamiento', en: 'Critical flooding sector', pt: 'Setor crítico de alagamento' })
                          : tr(lang, { es: 'Cuenca / zona inundable', en: 'Flood-prone basin / zone', pt: 'Bacia / zona alagável' })}
                      </span>
                      {climaSnapshot?.ok && appSettings.weatherRainAlertEnabled && (
                        <span className={`badge ${customRainAlert ? 'danger' : 'ok'}`}>
                          {customRainAlert
                            ? tr(lang, {
                                es: `🌧 Lluvia/alerta activa (${climaSnapshot.maxRain6h} mm/h ≥ ${appSettings.weatherRainMinMm} mm)`,
                                en: `🌧 Rain alert active (${climaSnapshot.maxRain6h} mm/h ≥ ${appSettings.weatherRainMinMm} mm)`,
                                pt: `🌧 Alerta de chuva ativa (${climaSnapshot.maxRain6h} mm/h ≥ ${appSettings.weatherRainMinMm} mm)`,
                              })
                            : tr(lang, {
                                es: `Clima CABA: sin lluvia intensa (${climaSnapshot.rainMm} mm)`,
                                en: `CABA weather: no heavy rain (${climaSnapshot.rainMm} mm)`,
                                pt: `Clima CABA: sem chuva forte (${climaSnapshot.rainMm} mm)`,
                              })}
                        </span>
                      )}
                    </div>
                    <div style={{ fontSize: 12, lineHeight: 1.4 }}>{rp.detalle}</div>
                    {Number(rp.sup_m2 || 0) > 0 && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Superficie de cuenca', en: 'Basin area', pt: 'Área da bacia' })}</span>
                        <strong>{(Number(rp.sup_m2) / 10_000).toFixed(1)} ha</strong>
                      </div>
                    )}
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {tr(lang, {
                        es: 'Evitá estacionar en zonas bajas o bocacalles anegables si hay pronóstico de tormenta o alerta del SMN.',
                        en: 'Avoid parking in low-lying areas or flood-prone corners during storm forecasts or SMN alerts.',
                        pt: 'Evite estacionar em áreas baixas ou esquinas alagáveis se houver previsão de tempestade ou alerta do SMN.',
                      })}
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={rp.nombre} lang={lang} coordinateFormat={appSettings.coordinateFormat} preferredNavApp={appSettings.preferredNavApp} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'corte_obra' ? (
              (() => {
                const cp = selected.props;
                const isLive = cp.kind === 'corte_vivo';
                const cleanStreet = formatCabaAddress(cp.nombre);
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {isLive
                            ? tr(lang, { es: 'Corte de Tránsito en Vivo', en: 'Live Road Closure', pt: 'Interdição de Trânsito ao Vivo' })
                            : tr(lang, { es: 'Obra Vial / Tramo en Construcción', en: 'Roadwork / Construction Zone', pt: 'Obra Viária / Trecho em Construção' })}
                        </strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>{cleanStreet || cp.nombre}</div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge danger">
                      {isLive
                        ? tr(lang, { es: 'API Transporte GCBA (en vivo)', en: 'GCBA Transport API (live)', pt: 'API Transporte GCBA (ao vivo)' })
                        : tr(lang, { es: 'Obra vial registrada (OSM)', en: 'Recorded roadwork (OSM)', pt: 'Obra viária registrada (OSM)' })}
                    </span>
                    {cp.detalle && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Detalle', en: 'Details', pt: 'Detalhe' })}</span>
                        <strong>{cp.detalle}</strong>
                      </div>
                    )}
                    {cp.horario && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Estado', en: 'Status', pt: 'Estado' })}</span>
                        <strong>{cp.horario}</strong>
                      </div>
                    )}
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanStreet || cp.nombre} lang={lang} coordinateFormat={appSettings.coordinateFormat} preferredNavApp={appSettings.preferredNavApp} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'contenedor' ? (
              (() => {
                const kp = selected.props;
                const isVerde = kp.kind === 'verde';
                const cleanAddr = formatCabaAddress(kp.dir);
                const barrio = formatCabaBarrio(kp.barrio);
                const sub = [cleanAddr, barrio].filter(Boolean).join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {isVerde
                            ? tr(lang, { es: 'Contenedor Verde (Reciclables)', en: 'Green Recycling Container', pt: 'Contêiner Verde (Recicláveis)' })
                            : tr(lang, { es: 'Contenedor de Residuos en Calzada', en: 'Street Waste Container', pt: 'Contêiner de Resíduos na Via' })}
                        </strong>
                        {sub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{sub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge warn">
                      {tr(lang, {
                        es: 'Ocupa ~2–3 m de cordón · no obstruir descarga',
                        en: 'Occupies ~2–3 m of curb · do not block pickup',
                        pt: 'Ocupa ~2–3 m de meio-fio · não obstruir a coleta',
                      })}
                    </span>
                    {kp.eq && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Tipo de carga', en: 'Loader type', pt: 'Tipo de carga' })}</span>
                        <strong>{kp.eq}</strong>
                      </div>
                    )}
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {tr(lang, {
                        es: 'Dejá margen suficiente para la maniobra del camión recolector y evitar roces o multas por obstrucción. Fuente: GCBA Higiene Urbana.',
                        en: 'Leave enough clearance for the waste truck to avoid scratches or obstruction fines. Source: GCBA Urban Hygiene.',
                        pt: 'Deixe margem suficiente para a manobra do caminhão de coleta e evite danos ou multas por obstrução. Fonte: GCBA Higiene Urbana.',
                      })}
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || sub} lang={lang} coordinateFormat={appSettings.coordinateFormat} preferredNavApp={appSettings.preferredNavApp} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'playa_publica' ? (
              (() => {
                const pp = selected.props;
                const cleanAddr = formatCabaAddress(pp.dir);
                const barrio = formatCabaBarrio(pp.barrio);
                const sub = [cleanAddr, barrio].filter(Boolean).join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {pp.nombre || tr(lang, { es: 'Playa Pública Concesionada', en: 'Public Concessioned Parking Lot', pt: 'Estacionamento Público Concedido' })}
                        </strong>
                        {sub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{sub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge ok">
                      {tr(lang, {
                        es: 'Playa pública concesionada GCBA',
                        en: 'GCBA concessioned public parking lot',
                        pt: 'Estacionamento público concedido GCBA',
                      })}
                    </span>
                    {pp.tipo && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Modalidad', en: 'Type', pt: 'Modalidade' })}</span>
                        <strong>{pp.tipo}</strong>
                      </div>
                    )}
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || pp.nombre} lang={lang} coordinateFormat={appSettings.coordinateFormat} preferredNavApp={appSettings.preferredNavApp} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'camara_control' ? (
              (() => {
                const cm = selected.props;
                const cleanAddr = formatCabaAddress(cm.dir);
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {tr(lang, {
                            es: 'Cámara Fija de Control Vehicular',
                            en: 'Fixed Traffic Enforcement Camera',
                            pt: 'Câmera Fixa de Fiscalização Viária',
                          })}
                        </strong>
                        {cleanAddr && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{cleanAddr}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge danger">
                      {cm.tipo || tr(lang, { es: 'Fiscalización electrónica', en: 'Electronic enforcement', pt: 'Fiscalização eletrônica' })}
                    </span>
                    {cm.id && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Equipo GCBA', en: 'GCBA Unit', pt: 'Equipamento GCBA' })}</span>
                        <strong>{cm.id}</strong>
                      </div>
                    )}
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {tr(lang, {
                        es: 'Punto oficial con fiscalización electrónica (mal estacionamiento, carriles exclusivos, senda peatonal o velocidad). Fuente: GCBA Tránsito.',
                        en: 'Official electronic enforcement point (illegal parking, bus lanes, crosswalk, or speed). Source: GCBA Transit.',
                        pt: 'Ponto oficial com fiscalização eletrônica (estacionamento irregular, faixas exclusivas, faixa de pedestres ou velocidade). Fonte: GCBA Trânsito.',
                      })}
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || cm.id} lang={lang} coordinateFormat={appSettings.coordinateFormat} preferredNavApp={appSettings.preferredNavApp} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'cargador_ev' ? (
              (() => {
                const evp = selected.props;
                const cleanAddr = formatCabaAddress(evp.dir);
                const barrio = formatCabaBarrio(evp.barrio);
                const sub = [cleanAddr, barrio].filter(Boolean).join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {evp.nombre || tr(lang, { es: 'Cargador Eléctrico (EV)', en: 'Electric Vehicle Charger (EV)', pt: 'Carregador Elétrico (EV)' })}
                        </strong>
                        {sub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{sub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className="badge ok">⚡ {evp.op || tr(lang, { es: 'Red EV', en: 'EV Network', pt: 'Rede EV' })}</span>
                      {evp.acceso && <span className="badge temp">{evp.acceso}</span>}
                    </div>
                    {evp.conn && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Conectores / Potencia', en: 'Connectors / Power', pt: 'Conectores / Potência' })}</span>
                        <strong>{evp.conn}</strong>
                      </div>
                    )}
                    {evp.horas && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Horario', en: 'Hours', pt: 'Horário' })}</span>
                        <strong>{evp.horas}</strong>
                      </div>
                    )}
                    {evp.cap && (
                      <div className="kv-row">
                        <span>{tr(lang, { es: 'Puestos de carga', en: 'Charging bays', pt: 'Vagas de recarga' })}</span>
                        <strong>{evp.cap}</strong>
                      </div>
                    )}
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {tr(lang, {
                        es: 'Catálogo EV Baquía extendido (OpenStreetMap + red pública CABA). Confirmá disponibilidad y conector en la app del operador.',
                        en: 'Extended Baquía EV catalog (OpenStreetMap + CABA public network). Confirm live availability and plug in the operator app.',
                        pt: 'Catálogo EV Baquía estendido (OpenStreetMap + rede pública CABA). Confirme disponibilidade e conector no app da operadora.',
                      })}
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || evp.nombre} lang={lang} coordinateFormat={appSettings.coordinateFormat} preferredNavApp={appSettings.preferredNavApp} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'arbolado_riesgo' ? (
              (() => {
                const ap = selected.props;
                const niv = Number(ap.niv || 1);
                const customWindAlert =
                  appSettings.weatherWindAlertEnabled &&
                  Boolean(
                    climaSnapshot?.ok &&
                      (climaSnapshot.windAlert ||
                        climaSnapshot.gustKmh >= appSettings.weatherWindMinKmh ||
                        climaSnapshot.windKmh >= appSettings.weatherWindMinKmh),
                  );
                const nivLabel =
                  niv >= 5
                    ? tr(lang, { es: 'Nivel 5/5 · Arbolado extremo / gran porte', en: 'Level 5/5 · Extreme / large canopy', pt: 'Nível 5/5 · Arborização extrema / grande porte' })
                    : niv === 4
                      ? tr(lang, { es: 'Nivel 4/5 · Arbolado muy denso', en: 'Level 4/5 · Very dense trees', pt: 'Nível 4/5 · Arborização muito densa' })
                      : niv === 3
                        ? tr(lang, { es: 'Nivel 3/5 · Arbolado denso', en: 'Level 3/5 · Dense trees', pt: 'Nível 3/5 · Arborização densa' })
                        : niv === 2
                          ? tr(lang, { es: 'Nivel 2/5 · Arbolado moderado', en: 'Level 2/5 · Moderate trees', pt: 'Nível 2/5 · Arborização moderada' })
                          : tr(lang, { es: 'Nivel 1/5 · Arbolado bajo', en: 'Level 1/5 · Low tree density', pt: 'Nível 1/5 · Arborização baixa' });
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {tr(lang, {
                            es: 'Arbolado Lineal de Gran Porte',
                            en: 'Large Street Tree Canopy',
                            pt: 'Arborização Viária de Grande Porte',
                          })}
                        </strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {ap.com ? `${tr(lang, { es: `Comuna ${ap.com}`, en: `District ${ap.com}`, pt: `Comuna ${ap.com}` })} · ` : ''}
                          {tr(lang, {
                            es: 'Celda 140 m (árboles ≥ 12 m o DAP ≥ 45 cm)',
                            en: '140 m cell (trees ≥ 12 m or DBH ≥ 45 cm)',
                            pt: 'Célula 140 m (árvores ≥ 12 m ou DAP ≥ 45 cm)',
                          })}
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className={`badge ${niv >= 4 ? 'warn' : 'ok'}`}>{nivLabel}</span>
                      {climaSnapshot?.ok && appSettings.weatherWindAlertEnabled && (
                        <span className={`badge ${customWindAlert ? 'danger' : 'ok'}`}>
                          {customWindAlert
                            ? tr(lang, {
                                es: `💨 Ráfagas fuertes (${climaSnapshot.gustKmh} km/h ≥ ${appSettings.weatherWindMinKmh} km/h) · riesgo de ramas`,
                                en: `💨 Strong gusts (${climaSnapshot.gustKmh} km/h ≥ ${appSettings.weatherWindMinKmh} km/h) · falling branch risk`,
                                pt: `💨 Rajadas fortes (${climaSnapshot.gustKmh} km/h ≥ ${appSettings.weatherWindMinKmh} km/h) · risco de galhos`,
                              })
                            : tr(lang, {
                                es: `Viento CABA: ${climaSnapshot.windKmh} km/h (ráf. ${climaSnapshot.gustKmh} km/h)`,
                                en: `CABA wind: ${climaSnapshot.windKmh} km/h (gusts ${climaSnapshot.gustKmh} km/h)`,
                                pt: `Vento CABA: ${climaSnapshot.windKmh} km/h (raj. ${climaSnapshot.gustKmh} km/h)`,
                              })}
                        </span>
                      )}
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Ejemplares grandes', en: 'Large specimens', pt: 'Exemplares grandes' })}</span>
                      <strong>
                        {tr(lang, { es: `${ap.cnt} árboles`, en: `${ap.cnt} trees`, pt: `${ap.cnt} árvores` })}
                      </strong>
                    </div>
                    <div className="kv-row">
                      <span>{tr(lang, { es: 'Altura máxima / Especie', en: 'Max height / Species', pt: 'Altura máxima / Espécie' })}</span>
                      <strong>
                        {ap.max_h} m · {ap.esp}
                      </strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {tr(lang, {
                        es: 'Útil para buscar sombra en días calurosos y evitar caída de ramas ante alertas de viento fuerte o granizo del SMN. Fuente: GCBA Arbolado.',
                        en: 'Useful for finding shade on hot days and avoiding falling branches during strong wind or hail alerts (SMN). Source: GCBA Trees.',
                        pt: 'Útil para buscar sombra em dias quentes e evitar queda de galhos em alertas de vento forte ou granizo do SMN. Fonte: GCBA Arborização.',
                      })}
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={`Arbolado ${ap.esp}`} lang={lang} coordinateFormat={appSettings.coordinateFormat} preferredNavApp={appSettings.preferredNavApp} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'estadio_acarreo' ? (
              (() => {
                const ea = selected.props;
                const isPlaya = ea.kind === 'playa_acarreo';
                const cleanAddr = formatCabaAddress(ea.dir);
                const barrio = formatCabaBarrio(ea.barrio);
                const sub = [cleanAddr, barrio].filter(Boolean).join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {isPlaya
                            ? ea.nombre
                            : ea.kind === 'estadio_zona'
                              ? ea.nombre
                              : tr(lang, {
                                  es: `Estadio / Polo de Eventos: ${ea.nombre}`,
                                  en: `Stadium / Event Venue: ${ea.nombre}`,
                                  pt: `Estádio / Polo de Eventos: ${ea.nombre}`,
                                })}
                        </strong>
                        {sub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{sub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className={`badge ${isPlaya ? 'danger' : 'warn'}`}>
                      {isPlaya
                        ? tr(lang, { es: 'Playa Oficial de Acarreo GCBA (24 h)', en: 'Official GCBA Impound Lot (24h)', pt: 'Pátio Oficial de Reboque GCBA (24h)' })
                        : tr(lang, { es: 'Zona de eventos masivos (±320 m)', en: 'Mass event zone (±320 m)', pt: 'Zona de eventos massivos (±320 m)' })}
                    </span>
                    {ea.horario && (
                      <div className="kv-row">
                        <span>
                          {isPlaya
                            ? tr(lang, { es: 'Atención y contacto', en: 'Hours & contact', pt: 'Atendimento e contato' })
                            : tr(lang, { es: 'Operativos', en: 'Operations', pt: 'Operações' })}
                        </span>
                        <strong>{ea.horario}</strong>
                      </div>
                    )}
                    {isPlaya && (
                      <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                        {tr(lang, {
                          es: 'Para retirar un vehículo acarreado llevá DNI, licencia, cédula (o autorizado) y seguro al día. Consultá primero por patente en “Dónde está mi auto” (buenosaires.gob.ar) o WhatsApp +54 11 4025-9298.',
                          en: 'To retrieve a towed vehicle bring ID, driver license, registration card (or authorization), and active insurance. Check by plate first at buenosaires.gob.ar or WhatsApp +54 11 4025-9298.',
                          pt: 'Para retirar um veículo rebocado leve documento, CNH, registro do veículo (ou autorização) e seguro em dia. Consulte primeiro pela placa em buenosaires.gob.ar ou WhatsApp +54 11 4025-9298.',
                        })}
                      </div>
                    )}
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={cleanAddr || ea.nombre}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      preferredNavApp={appSettings.preferredNavApp}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'ochava' ? (
              (() => {
                const op = selected.props;
                const cleanCorner = formatCabaAddress(op.calles) || 'CABA';
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{t(lang, 'ochavaTitle')}</strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>{cleanCorner}</div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge danger">{t(lang, 'ochavaBadge')}</span>
                    <div style={{ fontSize: 11.5, color: 'var(--muted)', lineHeight: 1.45 }}>
                      {t(lang, 'ochavaDesc')}
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={cleanCorner}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      preferredNavApp={appSettings.preferredNavApp}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'driveway' ? (
              (() => {
                const dp = selected.props;
                const isMly = dp.src === 'mly' || dp.src === 'mapillary';
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{t(lang, 'drivewayTitle')}</strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {isMly
                            ? t(lang, 'drivewaySourceMly', { year: dp.yr || '—' })
                            : t(lang, 'drivewaySourceOsm')}
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge warn">{t(lang, 'drivewayBadge')}</span>
                    <div style={{ fontSize: 11.5, color: 'var(--muted)', lineHeight: 1.45 }}>
                      {t(lang, 'drivewayDesc')}
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={dp.nom || undefined}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      preferredNavApp={appSettings.preferredNavApp}
                      showMapillaryAttribution={isMly}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'reserva_5m' ? (
              (() => {
                const rp = selected.props;
                const isDisabled = rp.kind === 'disabled_5m' || rp.kind === 'disabled';
                const isMly = rp.src === 'mly' || rp.src === 'mapillary';
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {isDisabled ? t(lang, 'reserva5mDisabledTitle') : t(lang, 'reserva5mTitle')}
                        </strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {isMly ? `Mapillary (CC BY-SA 4.0) · ${rp.yr || '—'}` : 'OpenStreetMap (ODbL)'}
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)} aria-label={t(lang, 'close')}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge info">{t(lang, 'reserva5mBadge')}</span>
                    <div style={{ fontSize: 11.5, color: 'var(--muted)', lineHeight: 1.45 }}>
                      {t(lang, 'reserva5mDesc')}
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      lang={lang}
                      coordinateFormat={appSettings.coordinateFormat}
                      preferredNavApp={appSettings.preferredNavApp}
                      showMapillaryAttribution={isMly}
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : null}
          </div>

          {/* Configurable Reminder Card */}
          <div className="card">
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8, gap: 6, flexWrap: 'wrap' }}>
              <label style={{ display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer', fontSize: 12, fontWeight: 700 }}>
                <input
                  type="checkbox"
                  checked={remEnabled}
                  onChange={(e) => setRemEnabled(e.target.checked)}
                />
                {remEnabled ? <Bell size={13} /> : <BellOff size={13} />}{' '}
                {tr(lang, {
                  es: 'Recordatorio configurable',
                  en: 'Configurable reminder',
                  pt: 'Lembrete configurável',
                })}
              </label>
              <div style={{ display: 'flex', gap: 4 }}>
                {remEnabled && reminderPreview && (
                  <button
                    type="button"
                    className="btn chip"
                    title={tr(lang, {
                      es: 'Agendar alarma offline en tu calendario nativo (.ics)',
                      en: 'Schedule offline alarm in your calendar (.ics)',
                      pt: 'Agendar alarme offline no seu calendário (.ics)',
                    })}
                    onClick={() => {
                      const selVer = selected?.type === 'vereda' ? selected.props : null;
                      downloadParkingReminderIcs({
                        street: selVer ? selVer.calle : reminderPreview.title,
                        altura: selVer ? selVer.alt : '',
                        barrio: selVer ? selVer.barrio : '',
                        targetMs: reminderPreview.atMs,
                        leadMin: remLeadMin,
                        isMetered: reminderPreview.isMed,
                        blinkayAddress:
                          selVer && reminderPreview.isMed
                            ? normalizeStreetForBlinkay(selVer.calle, selVer.alt)
                            : undefined,
                        lang,
                      });
                      pushToast(
                        tr(lang, { es: '📅 Alarma .ics lista', en: '📅 .ics alarm ready', pt: '📅 Alarme .ics pronto' }),
                        tr(lang, {
                          es: `Abrí el archivo para agendar el aviso ${remLeadMin} min antes (funciona aun con la app cerrada).`,
                          en: `Open the file to schedule the ${remLeadMin}-min reminder (works even when the app is closed).`,
                          pt: `Abra o arquivo para agendar o lembrete ${remLeadMin} min antes (funciona mesmo com o app fechado).`,
                        }),
                        'ok',
                      );
                    }}
                  >
                    <CalendarPlus size={12} /> .ics
                  </button>
                )}
                <button
                  type="button"
                  className="btn chip"
                  onClick={() => {
                    if (!remEnabled) {
                      pushToast(
                        tr(lang, { es: 'Recordatorio desactivado', en: 'Reminder disabled', pt: 'Lembrete desativado' }),
                        tr(lang, {
                          es: 'Activalo para recibir avisos previos al cambio horario.',
                          en: 'Enable it to get notified before the rule changes.',
                          pt: 'Ative para receber alertas antes da mudança de regra.',
                        }),
                        'info',
                      );
                      return;
                    }
                    if (!reminderPreview) {
                      handleTestAlarm();
                      return;
                    }
                    const fireTxt = fmtArtShort(
                      Math.max(activeStartMs, reminderPreview.atMs - remLeadMin * 60_000),
                      liveNowMs,
                      lang,
                    );
                    playReminderFeedback({
                      soundEnabled: appSettings.soundAlerts,
                      hapticEnabled: appSettings.hapticAlerts,
                      alarmTone: appSettings.alarmTone,
                      customAudioUrl: customAudioUrlRef.current,
                      alarmVolume: appSettings.alarmVolume,
                      fadeInSeconds: appSettings.fadeInSeconds,
                      vibrationPattern: appSettings.vibrationPattern,
                      vibrationOnly: appSettings.vibrationOnly,
                      ttsEnabled: appSettings.ttsAlerts,
                      ttsText: t(lang, 'testAlarmSpeech', { mins: remLeadMin }),
                      ttsSpeechRate: appSettings.ttsSpeechRate,
                      ttsVoiceName: appSettings.ttsVoiceName,
                      lang,
                      isPreview: true,
                    });
                    pushToast(
                      tr(lang, {
                        es: `🔔 Vista previa (${fireTxt})`,
                        en: `🔔 Preview (${fireTxt})`,
                        pt: `🔔 Prévia (${fireTxt})`,
                      }),
                      tr(lang, {
                        es: `${reminderPreview.title}: en ${remLeadMin} min cambia el régimen (${fmtArtShort(reminderPreview.atMs, liveNowMs, 'es')}).`,
                        en: `${reminderPreview.title}: rule changes in ${remLeadMin} min (${fmtArtShort(reminderPreview.atMs, liveNowMs, 'en')}).`,
                        pt: `${reminderPreview.title}: a regra muda em ${remLeadMin} min (${fmtArtShort(reminderPreview.atMs, liveNowMs, 'pt')}).`,
                      }),
                      reminderPreview.isMed ? 'warn' : 'danger',
                      reminderPreview.isMed ? 'https://webapp.blinkay.app/' : undefined,
                      reminderPreview.isMed ? t(lang, 'openBlinkay') : undefined,
                    );
                  }}
                >
                  {t(lang, 'testAlarmBtn')}
                </button>
              </div>
            </div>

            <div style={{ opacity: remEnabled ? 1 : 0.45, display: 'flex', flexDirection: 'column', gap: 6 }}>
              <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 4 }}>
                {[15, 30, 45, 60, 120].map((m) => (
                  <button
                    key={m}
                    type="button"
                    className={`btn chip ${remLeadMin === m ? 'primary' : ''}`}
                    onClick={() => setRemLeadMin(m)}
                  >
                    {m < 60 ? `${m}m` : `${m / 60}h`}
                  </button>
                ))}
                <input
                  type="number"
                  min={5}
                  max={720}
                  className="input"
                  style={{ width: 58, padding: '3px 6px', textAlign: 'center' }}
                  aria-label={tr(lang, {
                    es: 'Minutos de anticipación del recordatorio',
                    en: 'Reminder lead time in minutes',
                    pt: 'Minutos de antecedência do lembrete',
                  })}
                  value={remLeadMin}
                  onChange={(e) => setRemLeadMin(Math.max(5, Math.min(720, Number(e.target.value) || 30)))}
                />
                <span style={{ fontSize: 11, color: 'var(--muted)' }}>
                  {tr(lang, { es: 'min antes', en: 'min before', pt: 'min antes' })}
                </span>
              </div>

              <div className="card muted" style={{ padding: '7px 9px', fontSize: 11 }}>
                {!remEnabled ? (
                  <span style={{ color: 'var(--muted)' }}>
                    {tr(lang, {
                      es: 'Desactivado. Habilitalo según tu actividad.',
                      en: 'Disabled. Enable it whenever you park.',
                      pt: 'Desativado. Ative conforme sua necessidade.',
                    })}
                  </span>
                ) : reminderPreview ? (
                  <>
                    <strong>
                      {t(lang, 'alarmAt', {
                        time: fmtArtShort(Math.max(activeStartMs, reminderPreview.atMs - remLeadMin * 60_000), liveNowMs, lang),
                      })}
                    </strong>{' '}
                    ({remLeadMin} min · {reminderPreview.title} · {fmtArtShort(reminderPreview.atMs, liveNowMs, lang)}).
                  </>
                ) : (
                  <span style={{ color: '#10b981' }}>
                    {tr(lang, {
                      es: '✓ Sin vencimiento horario inminente.',
                      en: '✓ No upcoming rule change in this window.',
                      pt: '✓ Sem mudança de regra iminente nesta janela.',
                    })}
                  </span>
                )}
              </div>
            </div>
          </div>

          {/* Blinkay Real-Window Cost & Direct Links */}
          <div className="card">
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 6 }}>
              <strong style={{ fontSize: 12 }}>
                {tr(lang, {
                  es: 'Estacionamiento Medido (Blinkay)',
                  en: 'Metered Parking (Blinkay)',
                  pt: 'Estacionamento Rotativo (Blinkay)',
                })}
              </strong>
              <span className={`badge ${medWindow.nowActive ? 'paid' : medWindow.crossesIntoActive ? 'warn' : 'ok'}`}>
                {medWindow.nowActive
                  ? medWindow.firstOffMs
                    ? tr(lang, {
                        es: `Pago hasta ${fmtArtHM(medWindow.firstOffMs)}`,
                        en: `Paid until ${fmtArtHM(medWindow.firstOffMs)}`,
                        pt: `Pago até ${fmtArtHM(medWindow.firstOffMs)}`,
                      })
                    : tr(lang, { es: 'Vigente ahora', en: 'Active now', pt: 'Ativo agora' })
                  : medWindow.crossesIntoActive && medWindow.firstOnMs
                    ? tr(lang, {
                        es: `⚠ Arranca ${fmtArtShort(medWindow.firstOnMs, liveNowMs, 'es')}`,
                        en: `⚠ Starts ${fmtArtShort(medWindow.firstOnMs, liveNowMs, 'en')}`,
                        pt: `⚠ Começa ${fmtArtShort(medWindow.firstOnMs, liveNowMs, 'pt')}`,
                      })
                    : tr(lang, { es: 'Gratis en tu estadía', en: 'Free during stay', pt: 'Grátis na estadia' })}
              </span>
            </div>

            <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 8 }}>
              {medWindow.activeMins > 0
                ? tr(lang, {
                    es: `Tiempo pago en tu estadía de ${stayHours} h: ${fmtDuration(medWindow.activeMins)}.`,
                    en: `Paid time during your ${stayHours}h stay: ${fmtDuration(medWindow.activeMins)}.`,
                    pt: `Tempo pago na sua estadia de ${stayHours}h: ${fmtDuration(medWindow.activeMins)}.`,
                  })
                : tr(lang, {
                    es: `Estadía de ${stayHours} h fuera de franja paga (Lun–Vie 8–20 / Sáb 8–13).`,
                    en: `${stayHours}h stay outside metered hours (Mon–Fri 8am–8pm / Sat 8am–1pm).`,
                    pt: `Estadia de ${stayHours}h fora do horário pago (Seg–Sex 8h–20h / Sáb 8h–13h).`,
                  })}
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
              <div className="card muted" style={{ padding: 8 }}>
                <div style={{ fontSize: 10, color: 'var(--muted)' }}>
                  {tr(lang, { es: 'Tarifa Simple', en: 'Flat Rate', pt: 'Tarifa Simples' })}
                </div>
                <div style={{ fontSize: 17, fontWeight: 800, color: '#3b82f6' }}>
                  ${blinkayCost.simple.toLocaleString('es-AR')}
                </div>
                <div style={{ fontSize: 10, color: 'var(--muted)' }}>
                  {tr(lang, { es: '$1.000/h fija', en: '$1,000/h flat', pt: '$1.000/h fixa' })}
                </div>
              </div>
              <div className="card muted" style={{ padding: 8, borderColor: 'rgba(139,92,246,0.4)' }}>
                <div style={{ fontSize: 10, color: 'var(--muted)' }}>
                  {tr(lang, { es: 'Tarifa Progresiva', en: 'Progressive Rate', pt: 'Tarifa Progressiva' })}
                </div>
                <div style={{ fontSize: 17, fontWeight: 800, color: '#8b5cf6' }}>
                  ${blinkayCost.progresiva.toLocaleString('es-AR')}
                </div>
                <div style={{ fontSize: 10, color: 'var(--muted)' }}>{blinkayCost.progresivaSteps}</div>
              </div>
            </div>

            {appSettings.blinkayBudgetAlertEnabled &&
              Math.max(blinkayCost.simple, blinkayCost.progresiva) > appSettings.blinkayMaxBudgetArs && (
                <div
                  style={{
                    marginTop: 8,
                    padding: '6px 9px',
                    borderRadius: 8,
                    border: '1px solid rgba(245, 158, 11, 0.55)',
                    background: 'rgba(245, 158, 11, 0.12)',
                    fontSize: 11,
                    color: '#d97706',
                    fontWeight: 600,
                    lineHeight: 1.35,
                  }}
                >
                  ⚠{' '}
                  {t(lang, 'blinkayBudgetExceededWarn', {
                    max: appSettings.blinkayMaxBudgetArs.toLocaleString('es-AR'),
                  })}
                </div>
              )}

            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginTop: 8, paddingTop: 8, borderTop: '1px solid var(--border)' }}>
              <span style={{ fontSize: 11, color: 'var(--muted)' }}>{t(lang, 'openBlinkay')}:</span>
              <div style={{ display: 'flex', gap: 5 }}>
                <a href="https://webapp.blinkay.app/" target="_blank" rel="noopener noreferrer" className="btn chip">
                  Web
                </a>
                <a
                  href="https://play.google.com/store/apps/details?id=com.integrapark.iparkmerel"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="btn chip"
                >
                  Android
                </a>
                <a
                  href="https://apps.apple.com/ar/app/blinkay-smart-parking-app/id958170386"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="btn chip"
                >
                  iOS
                </a>
              </div>
            </div>

            <div style={{ fontSize: 10.5, color: 'var(--muted)', marginTop: 7, paddingTop: 7, borderTop: '1px solid var(--border)', lineHeight: 1.4 }}>
              <strong>{t(lang, 'residentsMibaLabel')}:</strong> {t(lang, 'residentsMibaDefault')}{' '}
              <a
                href="https://buenosaires.gob.ar/movilidad-e-infraestructura/movilidad/estacionamiento/beneficio-para-residentes"
                target="_blank"
                rel="noopener noreferrer"
                style={{ color: 'var(--accent)', fontWeight: 600 }}
              >
                GCBA ↗
              </a>
            </div>
          </div>
        </aside>
      </div>

      {/* Community Sign Report Modal (strictly requires signed-in user) */}
      {user && reportDraft && (
        <Suspense fallback={null}>
          <ReportModal
            initial={reportDraft}
            submitting={submittingReport}
            lang={lang}
            coordinateFormat={appSettings.coordinateFormat}
            onClose={() => setReportDraft(null)}
            onSubmit={handleCreateReport}
          />
        </Suspense>
      )}

      {/* ?mobileLogin=1 Quick Bridge Modal to link Google Account into Baquía Estacionar Android */}
      {mobileLoginOpen && (
        <div
          className="modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label={t(lang, 'accountSheetTitle')}
        >
          <div className="modal-card" style={{ maxWidth: 420 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10 }}>
              <div>
                <strong style={{ fontSize: 15 }}>{t(lang, 'accountSheetTitle')}</strong>
                <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                  {t(lang, 'appName')} Android · 1-tap
                </div>
              </div>
              <button
                type="button"
                className="btn chip"
                onClick={() => setMobileLoginOpen(false)}
                aria-label={t(lang, 'close')}
              >
                <X size={14} />
              </button>
            </div>

            {!user || user.isAnonymous ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                <p style={{ margin: 0, fontSize: 13, color: 'var(--muted)', lineHeight: 1.45 }}>
                  {tr(lang, {
                    es: 'Iniciá sesión con tu cuenta de Google acá y volverás automáticamente a Baquía Estacionar en Android sin copiar ningún código.',
                    en: 'Sign in with Google here and you will return automatically to Baquía Parking on Android without copying any code.',
                    pt: 'Entre com sua conta Google aqui e você voltará automaticamente ao Baquía Estacionar no Android sem copiar código.',
                  })}
                </p>
                <button
                  type="button"
                  className="btn primary"
                  disabled={mobileLinkBusy}
                  onClick={async () => {
                    if (mobileLinkBusy) return;
                    mobileAutoRedirectedRef.current = true;
                    setMobileLinkBusy(true);
                    try {
                      const authCtx = await ensureSignedIn();
                      if (!authCtx) {
                        mobileAutoRedirectedRef.current = false;
                        return;
                      }
                      const res = await authCtx.fb.requestMobileLinkCode(mobileLoginState);
                      setMobileLinkCode(res.code);
                      if (typeof window !== 'undefined') {
                        window.location.href = buildMobileDeepLink(res.code);
                      }
                    } catch (err) {
                      pushToast(
                        t(lang, 'accountSheetTitle'),
                        err instanceof Error
                          ? err.message
                          : tr(lang, { es: 'Intentá nuevamente.', en: 'Please try again.', pt: 'Tente novamente.' }),
                        'danger',
                      );
                    } finally {
                      setMobileLinkBusy(false);
                    }
                  }}
                >
                  <LogIn size={14} /> {t(lang, 'accountStartGoogle')}
                </button>
              </div>
            ) : (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                <div style={{ fontSize: 13, color: 'var(--muted)' }}>
                  {t(lang, 'accountTooltipSignedIn', { name: user.displayName || user.email || '' })}
                </div>
                {mobileLinkCode ? (
                  <>
                    <a
                      href={buildMobileDeepLink(mobileLinkCode)}
                      className="btn primary"
                      style={{ textAlign: 'center', textDecoration: 'none', justifyContent: 'center' }}
                    >
                      {t(lang, 'back')} · {t(lang, 'appName')}
                    </a>
                    <div
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 8,
                        padding: '8px 10px',
                        borderRadius: 10,
                        border: '1px solid var(--border)',
                        background: 'var(--surface-2, rgba(148,163,184,0.1))',
                      }}
                    >
                      <div>
                        <div style={{ fontSize: 10, color: 'var(--muted)' }}>
                          {tr(lang, { es: 'Código de respaldo (5 min)', en: 'Backup code (5 min)', pt: 'Código reserva (5 min)' })}
                        </div>
                        <code style={{ fontSize: 16, fontWeight: 800, letterSpacing: '0.16em' }}>
                          {mobileLinkCode}
                        </code>
                      </div>
                      <button
                        type="button"
                        className="btn chip"
                        onClick={() => {
                          void navigator.clipboard?.writeText(mobileLinkCode);
                          pushToast(
                            t(lang, 'copiedToast', { label: 'Code', value: mobileLinkCode }),
                            mobileLinkCode,
                            'ok',
                          );
                        }}
                      >
                        <Copy size={12} /> {t(lang, 'copyNumberAction')}
                      </button>
                    </div>
                  </>
                ) : (
                  <button
                    type="button"
                    className="btn primary"
                    disabled={mobileLinkBusy}
                    onClick={async () => {
                      setMobileLinkBusy(true);
                      try {
                        const fb = await ensureFirebaseReady();
                        const res = await fb.requestMobileLinkCode(mobileLoginState);
                        setMobileLinkCode(res.code);
                        if (typeof window !== 'undefined') {
                          window.location.href = buildMobileDeepLink(res.code);
                        }
                      } catch (err) {
                        pushToast(
                          t(lang, 'accountSheetTitle'),
                          err instanceof Error
                            ? err.message
                            : tr(lang, { es: 'Intentá nuevamente.', en: 'Please try again.', pt: 'Tente novamente.' }),
                          'danger',
                        );
                      } finally {
                        setMobileLinkBusy(false);
                      }
                    }}
                  >
                    {mobileLinkBusy ? t(lang, 'loading') : t(lang, 'accountLinkBtn')}
                  </button>
                )}
              </div>
            )}
          </div>
        </div>
      )}

      {/* Local Settings & Guide Modal (lazy-loaded on demand, 100% parity with Flutter Android) */}
      {settingsOpen && (
        <Suspense fallback={null}>
          <SettingsModal
            settings={appSettings}
            lang={lang}
            hasGps={Boolean(gpsCenter)}
            hasSearchAnchor={Boolean(searchAnchor)}
            isFullscreen={isFullscreen}
            isSignedIn={Boolean(user && !user.isAnonymous)}
            searchHistoryCount={searchHistory.length}
            cacheSizeLabel={cacheSizeLabel}
            clockSynced={clockStatus.source === 'server' || clockStatus.source === 'gps'}
            testAudioActive={testAudioActive}
            onChange={updateAppSettings}
            onImportAll={handleImportPreferences}
            onResetDefaults={handleResetDefaults}
            onToggleFullscreen={handleToggleFullscreen}
            onSetResidentMibaHere={handleSetResidentMibaHere}
            onBackupToCloud={handleBackupToCloud}
            onRestoreFromCloud={handleRestoreFromCloud}
            onClearSearchHistory={handleClearSearchHistory}
            onClearTempCache={handleClearTempCache}
            onRepeatQuickGuide={() => {
              setSettingsOpen(false);
              setQuickGuideOpen(true);
            }}
            onPickAudioFile={handlePickWebAudioFile}
            onStopTestAlarm={handleStopTestAlarm}
            onTestAlarm={handleTestAlarm}
            onNotify={pushToast}
            onClose={() => setSettingsOpen(false)}
          />
        </Suspense>
      )}

      {/* Park Here Modal with Advanced Calendar / Fixed-Time Alarm (parity with Android) */}
      {parkHereDraft && (
        <ParkHereModal
          key={editingSession ? `edit-${editingSession.id}-${editingSession.parkedAtMs}` : 'new-park'}
          draft={parkHereDraft}
          startMs={editingSession ? editingSession.parkedAtMs : evalStartMs}
          liveNowMs={liveNowMs}
          initialStayHours={stayHours}
          initialReminderEnabled={remEnabled}
          initialReminderLeadMin={remLeadMin}
          holidayMap={HOLIDAY_MAP}
          existingSession={activeSession}
          editingSession={editingSession}
          lang={lang}
          saving={savingParking}
          onClose={() => {
            setParkHereDraft(null);
            setEditingSession(null);
          }}
          onConfirm={handleConfirmParkHere}
        />
      )}

      {/* Mandatory first-use scrollwrap + checkbox Terms & Legal Disclaimer modal (v1) */}
      {(!legalDisclaimerAccepted || legalDialogOpen) && (
        <LegalScrollwrapModal
          lang={lang}
          mandatory={!legalDisclaimerAccepted}
          onAccept={() => {
            acceptLegalDisclaimer();
            setLegalDialogOpen(false);
          }}
          onClose={() => setLegalDialogOpen(false)}
        />
      )}

      {/* Voluntary Quick Guide Modal (accessible anytime via Settings) */}
      {quickGuideOpen && (
        <div
          className="modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label={t(lang, 'quickGuideTitle')}
          onClick={(e) => {
            if (e.target === e.currentTarget) setQuickGuideOpen(false);
          }}
        >
          <div className="modal-card" style={{ maxWidth: 440 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10 }}>
              <strong style={{ fontSize: 15 }}>{t(lang, 'quickGuideTitle')}</strong>
              <button
                type="button"
                className="btn chip"
                onClick={() => setQuickGuideOpen(false)}
                aria-label={t(lang, 'close')}
              >
                <X size={14} />
              </button>
            </div>
            <div style={{ fontSize: 12.5, lineHeight: 1.55, whiteSpace: 'pre-line', color: 'var(--fg)' }}>
              {t(lang, 'quickGuideBody')}
            </div>
            <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 14 }}>
              <button type="button" className="btn primary" onClick={() => setQuickGuideOpen(false)}>
                {t(lang, 'close')}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* OLED Auto-Dim Overlay (pointer-events-none, wakes immediately on any interaction) */}
      {isAutoDimmed && (
        <div
          aria-hidden="true"
          style={{
            position: 'fixed',
            inset: 0,
            background: 'rgba(0, 0, 0, 0.52)',
            pointerEvents: 'none',
            zIndex: 9990,
            transition: 'opacity 300ms ease',
          }}
        />
      )}
      </StreetRouteContext.Provider>
    </div>
  );
}

export default App;
