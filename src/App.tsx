import { Suspense, lazy, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { User } from 'firebase/auth';
import {
  AlertTriangle,
  Bell,
  BellOff,
  CalendarPlus,
  Car,
  ChevronDown,
  ChevronUp,
  Clock,
  Compass,
  Copy,
  ExternalLink,
  Flag,
  Lock,
  LogIn,
  LogOut,
  MapPin,
  Moon,
  RefreshCw,
  Search,
  Settings,
  Sun,
  ThumbsDown,
  ThumbsUp,
  Trash2,
  WifiOff,
  X,
} from 'lucide-react';
import { ParkingMap, type ParkingMapHandle } from './components/ParkingMap';
import { StreetInspectBar } from './components/StreetInspectBar';
import type { ParkingSettingsState } from './components/SettingsModal';
import { downloadParkingReminderIcs } from './core/calendarIcs';
import {
  getClockStatus,
  getOfficialNowMs,
  syncFromGpsTimestamp,
  syncOfficialClock,
  syncOfficialClockIfStale,
  type ClockStatus,
} from './core/officialClock';
import {
  RULE_LABELS,
  artDateTimeToEpochMs,
  buildHolidayMap,
  calcBlinkayCost,
  computeFeriaDowStates,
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
  normalizeStreetForBlinkay,
  resolveCajonAddress,
  resolveViaTitleAndSubtitle,
  toArtParts,
} from './core/parkingRules';
import { LayerSwatch } from './components/LayerSwatch';
import {
  DEFAULT_CABA_VIEW,
  loadPreferences,
  savePreferencesPatch,
  type MapViewport,
  type StoredPreferences,
} from './core/preferences';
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
  CATEGORY_LABELS,
  LAYER_CHIP_LABELS,
  type BarrioIndexItem,
  type EntornoKind,
  type HolidayItem,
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

function playReminderFeedback(soundEnabled: boolean, hapticEnabled: boolean): void {
  if (hapticEnabled && typeof navigator !== 'undefined' && typeof navigator.vibrate === 'function') {
    try {
      navigator.vibrate([140, 70, 140]);
    } catch {
      // ignore unsupported vibration
    }
  }
  if (!soundEnabled || typeof window === 'undefined') return;
  try {
    const AudioCtx =
      window.AudioContext ||
      (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!AudioCtx) return;
    const ctx = new AudioCtx();
    const now = ctx.currentTime;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(784, now);
    osc.frequency.setValueAtTime(1046, now + 0.12);
    gain.gain.setValueAtTime(0.001, now);
    gain.gain.exponentialRampToValueAtTime(0.14, now + 0.02);
    gain.gain.exponentialRampToValueAtTime(0.001, now + 0.28);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(now);
    osc.stop(now + 0.3);
    window.setTimeout(() => {
      ctx.close().catch(() => {});
    }, 500);
  } catch {
    // ignore autoplay restriction
  }
}

function normalizeDiacritics(raw: string): string {
  return raw
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .trim();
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

  const [darkMode, setDarkMode] = useState<boolean>(() => {
    if (typeof initialPrefs.darkMode === 'boolean') {
      return initialPrefs.darkMode;
    }
    if (typeof window === 'undefined') return true;
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  });

  // Local device settings (adapted from Baquía Radar: nearby radius, accessibility, visible chips, offline)
  const [appSettings, setAppSettings] = useState<ParkingSettingsState>(() => ({
    nearbyEnabled: initialPrefs.nearbyEnabled ?? false,
    nearbyRadiusMeters: initialPrefs.nearbyRadiusMeters ?? 500,
    nearbyAnchor: initialPrefs.nearbyAnchor ?? 'auto',
    visibleLayerChips: initialPrefs.visibleLayerChips ?? [...ALL_LAYER_CHIP_KEYS],
    uiScale: initialPrefs.uiScale ?? 'normal',
    highContrast: initialPrefs.highContrast ?? false,
    colorblindFriendly: initialPrefs.colorblindFriendly ?? false,
    highlightSelectedElement: initialPrefs.highlightSelectedElement ?? true,
    reducedMotion: initialPrefs.reducedMotion ?? false,
    hapticAlerts: initialPrefs.hapticAlerts ?? true,
    soundAlerts: initialPrefs.soundAlerts ?? true,
    offlineMode: initialPrefs.offlineMode ?? false,
  }));
  const appSettingsRef = useRef(appSettings);
  appSettingsRef.current = appSettings;
  const [settingsOpen, setSettingsOpen] = useState<boolean>(false);
  const [legendOpen, setLegendOpen] = useState<boolean>(() =>
    typeof window !== 'undefined' ? window.innerWidth >= 768 : true,
  );
  const [isFullscreen, setIsFullscreen] = useState<boolean>(false);

  // Reference anchors for the nearby radius filter
  const [gpsCenter, setGpsCenter] = useState<{ lng: number; lat: number } | null>(null);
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
  const [stayHours, setStayHours] = useState<number>(() => initialPrefs.stayHours ?? 3);

  // Configurable Reminder (opt-in + user lead minutes, persisted locally)
  const [remEnabled, setRemEnabled] = useState<boolean>(() => initialPrefs.remEnabled ?? true);
  const [remLeadMin, setRemLeadMin] = useState<number>(() => initialPrefs.remLeadMin ?? 30);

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
  const [drawerCollapsed, setDrawerCollapsed] = useState<boolean>(() =>
    typeof window !== 'undefined' ? window.innerWidth <= 920 : false,
  );

  // Address / Barrio Search
  const [searchText, setSearchText] = useState<string>('');
  const [searching, setSearching] = useState<boolean>(false);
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
  const [mobileLinkCode, setMobileLinkCode] = useState<string | null>(null);
  const [mobileLinkBusy, setMobileLinkBusy] = useState<boolean>(false);
  const mobileAutoRedirectedRef = useRef<boolean>(false);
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
  const firedReminderKeyRef = useRef<string>('');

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
        setToasts((prev) => prev.filter((t) => t.id !== id));
      }, 6500);
    },
    [],
  );

  const updateAppSettings = useCallback((patch: Partial<ParkingSettingsState>) => {
    setAppSettings((prev) => {
      const next = { ...prev, ...patch };
      savePreferencesPatch(next);
      return next;
    });
  }, []);

  const handleImportPreferences = useCallback((prefs: StoredPreferences) => {
    if (typeof prefs.darkMode === 'boolean') setDarkMode(prefs.darkMode);
    if (typeof prefs.stayHours === 'number') setStayHours(prefs.stayHours);
    if (typeof prefs.remEnabled === 'boolean') setRemEnabled(prefs.remEnabled);
    if (typeof prefs.remLeadMin === 'number') setRemLeadMin(prefs.remLeadMin);
    setAppSettings((prev) => {
      const next: ParkingSettingsState = {
        nearbyEnabled: prefs.nearbyEnabled ?? prev.nearbyEnabled,
        nearbyRadiusMeters: prefs.nearbyRadiusMeters ?? prev.nearbyRadiusMeters,
        nearbyAnchor: prefs.nearbyAnchor ?? prev.nearbyAnchor,
        visibleLayerChips: prefs.visibleLayerChips ?? prev.visibleLayerChips,
        uiScale: prefs.uiScale ?? prev.uiScale,
        highContrast: prefs.highContrast ?? prev.highContrast,
        colorblindFriendly: prefs.colorblindFriendly ?? prev.colorblindFriendly,
        highlightSelectedElement:
          prefs.highlightSelectedElement ?? prev.highlightSelectedElement,
        reducedMotion: prefs.reducedMotion ?? prev.reducedMotion,
        hapticAlerts: prefs.hapticAlerts ?? prev.hapticAlerts,
        soundAlerts: prefs.soundAlerts ?? prev.soundAlerts,
        offlineMode: prefs.offlineMode ?? prev.offlineMode,
      };
      savePreferencesPatch({ ...prefs, ...next });
      return next;
    });
  }, []);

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

  // Apply dark mode & accessibility attributes on <html>
  const didMountThemeRef = useRef(false);
  useEffect(() => {
    document.documentElement.classList.toggle('dark', darkMode);
    if (!didMountThemeRef.current) {
      didMountThemeRef.current = true;
      return;
    }
    savePreferencesPatch({ darkMode });
  }, [darkMode]);

  useEffect(() => {
    const root = document.documentElement;
    if (appSettings.uiScale === 'normal') root.removeAttribute('data-ui-scale');
    else root.setAttribute('data-ui-scale', appSettings.uiScale);
    if (appSettings.highContrast) root.setAttribute('data-contrast', 'high');
    else root.removeAttribute('data-contrast');
    if (appSettings.reducedMotion) root.setAttribute('data-motion', 'reduced');
    else root.removeAttribute('data-motion');
  }, [appSettings.uiScale, appSettings.highContrast, appSettings.reducedMotion]);

  // Never keep report pick mode or draft modal active after signing out
  useEffect(() => {
    if (!user) {
      setReportPickMode(false);
      setReportDraft(null);
    }
  }, [user]);

  const didMountPrefsRef = useRef(false);
  useEffect(() => {
    if (!didMountPrefsRef.current) {
      didMountPrefsRef.current = true;
      return;
    }
    savePreferencesPatch({ stayHours, remEnabled, remLeadMin });
  }, [stayHours, remEnabled, remLeadMin]);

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
      mobileLinkBusy ||
      mobileAutoRedirectedRef.current
    ) {
      return;
    }
    mobileAutoRedirectedRef.current = true;
    setMobileLinkBusy(true);
    void ensureFirebaseReady()
      .then((fb) => fb.requestMobileLinkCode())
      .then((res) => {
        setMobileLinkCode(res.code);
        if (typeof window !== 'undefined') {
          window.location.href = `baquiaparking://auth?code=${encodeURIComponent(res.code)}`;
        }
      })
      .catch(() => {
        mobileAutoRedirectedRef.current = false;
      })
      .finally(() => {
        setMobileLinkBusy(false);
      });
  }, [ensureFirebaseReady, mobileLinkBusy, mobileLinkCode, mobileLoginOpen, user]);

  const loadCommunityReports = useCallback(
    async (force = false) => {
      const fb = fbRef.current;
      if (!fb || !fb.auth.currentUser) return;
      setLoadingReports(true);
      try {
        const res = await fb.fetchPublicSignReports({ force });
        setReports(res.items);
        if (force) {
          pushToast(
            'Reportes actualizados',
            `${res.items.length} reporte${res.items.length === 1 ? '' : 's'} de la comunidad cargados.`,
            'info',
          );
        }
      } catch (err) {
        console.error(err);
        pushToast('No se pudieron cargar los reportes', 'Revisá tu conexión e intentá nuevamente.', 'warn');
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

  // Schedule local relative-delay reminder timer + missed-alert recovery when returning from background
  useEffect(() => {
    if (reminderTimerRef.current !== null) {
      window.clearTimeout(reminderTimerRef.current);
      reminderTimerRef.current = null;
    }
    if (!activeSession || !activeSession.reminderEnabled || !activeSession.nextChangeMs) return;

    const triggerMs = activeSession.nextChangeMs - activeSession.reminderLeadMin * 60_000;
    const alertKey = `${activeSession.id}:${activeSession.nextChangeMs}:${activeSession.reminderLeadMin}`;

    const fireAlert = () => {
      if (firedReminderKeyRef.current === alertKey) return;
      firedReminderKeyRef.current = alertKey;
      const isMed = activeSession.rule === 5 || activeSession.rule === 6;
      const nowMs = getOfficialNowMs();
      const minsLeft = Math.max(0, Math.round((activeSession.nextChangeMs - nowMs) / 60_000));
      const title =
        minsLeft <= 1
          ? isMed
            ? '🔔 ¡Arrancó el horario Blinkay!'
            : '🔔 ¡Pasó a PROHIBIDO ESTACIONAR!'
          : isMed
            ? `🔔 En ${minsLeft} min arranca Blinkay`
            : `🔔 En ${minsLeft} min pasa a PROHIBIDO`;
      const body = `${activeSession.street} ${activeSession.altura} (${fmtArtShort(activeSession.nextChangeMs, nowMs)}).`;
      playReminderFeedback(appSettingsRef.current.soundAlerts, appSettingsRef.current.hapticAlerts);
      pushToast(
        title,
        body,
        isMed ? 'warn' : 'danger',
        isMed ? 'https://webapp.blinkay.app/' : undefined,
        isMed ? 'Abrir Blinkay' : undefined,
      );
      if ('Notification' in window && Notification.permission === 'granted') {
        new Notification(title, { body, icon: '/icon.svg' });
      }
    };

    const scheduleOrRecover = () => {
      const nowOfficial = getOfficialNowMs();
      const delayMs = triggerMs - nowOfficial;
      if (delayMs <= 0) {
        // Recover missed alarm if browser suspended the tab while parked (within +20m of change)
        if (nowOfficial <= activeSession.nextChangeMs + 20 * 60_000) {
          fireAlert();
        }
        return;
      }
      if (delayMs > 24 * 3600_000) return;
      if (reminderTimerRef.current !== null) window.clearTimeout(reminderTimerRef.current);
      reminderTimerRef.current = window.setTimeout(fireAlert, delayMs);
    };

    scheduleOrRecover();
    const onVis = () => {
      if (document.visibilityState === 'visible') scheduleOrRecover();
    };
    document.addEventListener('visibilitychange', onVis);

    return () => {
      document.removeEventListener('visibilitychange', onVis);
      if (reminderTimerRef.current !== null) window.clearTimeout(reminderTimerRef.current);
    };
  }, [activeSession, pushToast]);

  // Helper: ensure signed in (lazy-loads Firebase SDK + triggers Google Sign-In on first save/report/vote/community)
  const ensureSignedIn = useCallback(async (): Promise<{ user: User; fb: FirebaseClientModule } | null> => {
    const fb = await ensureFirebaseReady();
    if (fb.auth.currentUser) return { user: fb.auth.currentUser, fb };
    const res = await fb.signInWithGoogle();
    if (res.user) return { user: res.user, fb };
    if (res.needsExternalBrowser) {
      setAuthFallbackUrl(fb.getStandaloneAuthUrl());
      pushToast(
        'Inicio de sesión requerido',
        'Si tu navegador bloqueó la ventana de Google, abrí la app en una pestaña nueva para iniciar sesión.',
        'warn',
      );
    }
    return null;
  }, [ensureFirebaseReady, pushToast]);

  const handleManualSignIn = async () => {
    const fb = await ensureFirebaseReady();
    const res = await fb.signInWithGoogle();
    if (res.user) {
      pushToast('Sesión iniciada', `Hola, ${res.user.displayName?.split(' ')[0] || 'Conductor'}.`, 'ok');
    } else if (res.needsExternalBrowser) {
      setAuthFallbackUrl(fb.getStandaloneAuthUrl());
    }
  };

  const handleCopyBlinkay = useCallback(
    (addr: string, rawLabel: string) => {
      const done = () => {
        pushToast(
          '📋 Dirección copiada para Blinkay',
          `${addr} (${rawLabel}). Verificá el tramo en Blinkay antes de confirmar.`,
          'ok',
          'https://webapp.blinkay.app/',
          'Abrir Blinkay Web',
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
      pushToast(`📋 ${label} copiada`, value, 'ok');
    },
    [pushToast],
  );

  // Save "Dónde estacioné" in Firestore (with deferred Google Sign-In)
  const handleParkHere = async (vereda: {
    props: {
      calle: string;
      alt: string;
      lado: 'I' | 'D' | '';
      barrio: string;
      rule: RuleCode;
      tar: '' | 'simple' | 'progresiva';
      conv?: number;
    };
    lngLat: [number, number];
  }) => {
    setSavingParking(true);
    try {
      const authCtx = await ensureSignedIn();
      if (!authCtx) return;

      if (remEnabled && 'Notification' in window && Notification.permission === 'default') {
        Notification.requestPermission().catch(() => {});
      }

      const ev = evaluateVeredaWindow(
        vereda.props.rule,
        evalStartMs,
        stayHours,
        HOLIDAY_MAP,
        liveNowMs,
        Number(vereda.props.conv || 0),
      );
      const blinkayAddr =
        vereda.props.rule === 5 || vereda.props.rule === 6
          ? normalizeStreetForBlinkay(vereda.props.calle, vereda.props.alt)
          : '';

      const existingIds = sessions.map((s) => s.id);
      const created = await authCtx.fb.saveParkingSession(
        {
          lat: vereda.lngLat[1],
          lng: vereda.lngLat[0],
          street: vereda.props.calle,
          altura: vereda.props.alt,
          lado: vereda.props.lado,
          barrio: vereda.props.barrio,
          rule: vereda.props.rule,
          tarifa: vereda.props.tar,
          blinkayAddress: blinkayAddr,
          parkedAtMs: activeStartMs,
          stayHours,
          reminderEnabled: remEnabled,
          reminderLeadMin: remLeadMin,
          nextChangeMs: ev.nextChangeMs || 0,
          note: '',
        },
        existingIds,
      );
      setSessions([created]);

      pushToast(
        '🚗 Ubicación guardada',
        `${vereda.props.calle} ${vereda.props.alt}${
          remEnabled && ev.nextChangeMs
            ? ` · Recordatorio ${remLeadMin} min antes (${fmtArtShort(ev.nextChangeMs - remLeadMin * 60_000, liveNowMs)}).`
            : '.'
        }`,
        'ok',
      );
    } catch {
      pushToast('No se pudo guardar', 'Revisá tu conexión e intentá nuevamente.', 'danger');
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
    if (!userRef.current) {
      pushToast('Iniciá sesión primero', 'Para reportar un cartel debés ingresar con tu cuenta de Google.', 'warn');
      setReportDraft(null);
      setReportPickMode(false);
      return;
    }
    setSubmittingReport(true);
    try {
      const fb = await ensureFirebaseReady();
      if (!fb.auth.currentUser) {
        pushToast('Sesión requerida', 'Volvé a iniciar sesión con Google para publicar el reporte.', 'warn');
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
      pushToast('Reporte publicado', `${CATEGORY_LABELS[payload.category]} en ${payload.street}.`, 'ok');
    } catch (err) {
      const msg = err instanceof Error ? err.message : '';
      if (msg.startsWith('RATE_LIMIT_ACTIVE:')) {
        const secs = msg.split(':')[1] || '60';
        pushToast(
          'Esperá un momento',
          `Por seguridad podés publicar 1 reporte por minuto. Intentá de nuevo en ~${secs} s.`,
          'warn',
        );
      } else {
        pushToast('Error al publicar', 'Verificá los campos e intentá de nuevo.', 'danger');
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
        vote === 'confirm' ? 'Confirmación registrada' : 'Reporte marcado como desactualizado',
        'Gracias por ayudar a mantener el mapa al día.',
        'ok',
      );
    } catch {
      pushToast('No se pudo registrar el voto', 'Intentá nuevamente.', 'danger');
    }
  };

  // Search barrio (instant local, accent-insensitive) or CABA street address (cached Nominatim with throttle/backoff)
  const handleSearch = async (e: React.FormEvent) => {
    e.preventDefault();
    const q = searchText.trim();
    if (!q) return;
    const qNorm = normalizeDiacritics(q);
    const barrioMatch = BARRIOS_SEARCH_INDEX.find((b) => b.norm.includes(qNorm))?.item;
    if (barrioMatch && !/\d/.test(q)) {
      setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
      mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      return;
    }
    if (qNorm.length < 3) {
      pushToast('Búsqueda muy corta', 'Escribí al menos 3 letras o elegí un barrio.', 'info');
      return;
    }

    const cacheMap = readGeocodeCache();
    const cachedHit = cacheMap[qNorm];
    if (cachedHit && Date.now() - cachedHit.ts < GEOCODE_CACHE_TTL_MS) {
      setSearchAnchor({ lng: cachedHit.lng, lat: cachedHit.lat, label: q });
      mapHandleRef.current?.flyTo(cachedHit.lng, cachedHit.lat, 16.5);
      return;
    }

    if (appSettingsRef.current.offlineMode) {
      if (barrioMatch) {
        setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast(
          'Modo sin conexión activo',
          'Buscá por barrio local o desactivá "Modo sin conexión" en Ajustes para geocodificar calles.',
          'warn',
        );
      }
      return;
    }

    const nowMs = Date.now();
    if (nowMs < nominatimBackoffUntilRef.current) {
      if (barrioMatch) {
        setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast('Buscador temporalmente limitado', 'Esperá unos segundos antes de buscar otra dirección.', 'warn');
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
            mapHandleRef.current?.flyTo(lng, lat, 16.5);
            return;
          }
        }
      }
      if (barrioMatch) {
        setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast('Sin resultados en CABA', `No encontramos "${q}" dentro de la Ciudad de Buenos Aires.`, 'info');
      }
    } catch (err) {
      if ((err as { name?: string })?.name === 'AbortError') return;
      if (barrioMatch) {
        setSearchAnchor({ lng: barrioMatch.center[0], lat: barrioMatch.center[1], label: barrioMatch.name });
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast('No se pudo buscar ahora', 'Verificá tu conexión o probá buscando por barrio.', 'warn');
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
      while ([0, 5, 6].includes(toArtParts(ms).dow) || HOLIDAY_MAP.has(toArtParts(ms).isoDate)) {
        ms += 86_400_000;
      }
      setCustomStartMs(ms);
      setTimeMode('custom');
      setStayHours(3);
    } else if (kind === 'night_22') {
      let ms = artDateTimeToEpochMs(nowArt.isoDate, '22:00');
      while ([0, 5, 6].includes(toArtParts(ms).dow) || HOLIDAY_MAP.has(toArtParts(ms).isoDate)) {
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
        pushToast('Modo sin conexión activo', 'Desactivalo en Ajustes para cargar reportes comunitarios.', 'warn');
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

  // Derive active nearby distance anchor (only active when nearbyEnabled === true)
  const nearbyCenter = useMemo<{ lng: number; lat: number } | null>(() => {
    if (!appSettings.nearbyEnabled) return null;
    if (appSettings.nearbyAnchor === 'gps') return gpsCenter ?? mapCenter;
    if (appSettings.nearbyAnchor === 'search') return searchAnchor ?? mapCenter;
    if (appSettings.nearbyAnchor === 'center') return mapCenter;
    return searchAnchor ?? gpsCenter ?? mapCenter;
  }, [appSettings.nearbyEnabled, appSettings.nearbyAnchor, gpsCenter, searchAnchor, mapCenter]);

  const nearbyRadiusMeters = appSettings.nearbyEnabled ? appSettings.nearbyRadiusMeters : null;

  const artStart = toArtParts(activeStartMs);
  const isNightTime = artStart.hour >= 20 || artStart.hour < 6;
  const todayHolidayName = HOLIDAY_MAP.get(artStart.isoDate);
  const tomorrowIso = toArtParts(activeStartMs + 86_400_000).isoDate;
  const tomorrowHolidayName = HOLIDAY_MAP.get(tomorrowIso);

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
      return { title: 'Avenidas (7–21 h)', atMs: aveWindow.firstOnMs, isMed: false, crosses: true };
    }
    if (medWindow.crossesIntoActive && medWindow.firstOnMs) {
      return { title: 'Zona Medida / Cajones', atMs: medWindow.firstOnMs, isMed: true, crosses: true };
    }
    if (medWindow.nowActive && medWindow.firstOffMs) {
      return { title: 'Cierre horario Medido', atMs: medWindow.firstOffMs, isMed: true, crosses: false };
    }
    return null;
  }, [selected, selectedVeredaEval, aveWindow, medWindow]);

  return (
    <div className="app-shell">
      {/* Toasts */}
      <div className="toast-host" role="status" aria-live="polite">
        {toasts.map((t) => (
          <div key={t.id} className={`toast ${t.tone}`}>
            <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8 }}>
              <strong>{t.title}</strong>
              <button
                type="button"
                style={{ background: 'none', border: 'none', color: 'var(--muted)', cursor: 'pointer' }}
                onClick={() => setToasts((p) => p.filter((x) => x.id !== t.id))}
              >
                <X size={13} />
              </button>
            </div>
            <div style={{ color: 'var(--muted)', marginTop: 3, lineHeight: 1.35 }}>{t.body}</div>
            {t.actionHref && (
              <div style={{ marginTop: 6 }}>
                <a
                  href={t.actionHref}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="btn primary chip"
                >
                  <ExternalLink size={12} /> {t.actionLabel || 'Abrir'}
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
            <h1>Baquía Estacionar · CABA</h1>
            <p>
              Hora oficial ART: <strong>{fmtArtShort(activeStartMs, liveNowMs)}</strong>
              {timeMode === 'custom' ? ' (simulada)' : ''} ·{' '}
              {clockStatus.source === 'server'
                ? 'sincronizada'
                : clockStatus.source === 'gps'
                  ? 'GPS'
                  : 'reloj local'}
              {todayHolidayName ? ` · Feriado: ${todayHolidayName}` : ''}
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
              placeholder="Calle, altura o barrio..."
              list="caba-barrios-list"
            />
            <datalist id="caba-barrios-list">
              {BARRIOS_LIST.map((b) => (
                <option key={b.name} value={b.name} />
              ))}
            </datalist>
            <button className="btn" type="submit" disabled={searching} title="Buscar dirección o barrio">
              <Search size={13} />
            </button>
          </form>

          <div className="bar-group">
            <button
              type="button"
              className={`btn chip ${timeMode === 'live' ? 'primary' : ''}`}
              onClick={() => applyQuickScenario('live')}
            >
              <Clock size={12} /> Ahora
            </button>
            <button
              type="button"
              className="btn chip"
              onClick={() => applyQuickScenario('eve_1930')}
              title="Simular día hábil 19:30 (3 h)"
            >
              19:30
            </button>
            <button
              type="button"
              className="btn chip"
              onClick={() => applyQuickScenario('night_22')}
              title="Simular noche hábil 22:00 (11 h)"
            >
              22:00 (11h)
            </button>
            <button
              type="button"
              className="btn chip"
              onClick={() => applyQuickScenario('sat_10')}
              title="Simular Sábado 10:00 (4 h)"
            >
              Sáb 10:00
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
              title="Hora de llegada (hora oficial Buenos Aires)"
            />
            <select
              className="select"
              style={{ padding: '4px 6px' }}
              value={stayHours}
              onChange={(e) => setStayHours(Number(e.target.value))}
              title="Duración estimada de estadía"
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
                ? 'Reportar un cartel de estacionamiento tocando el mapa'
                : 'Iniciá sesión con Google para reportar carteles'
            }
          >
            {user ? <Flag size={12} /> : <Lock size={11} />}{' '}
            {reportPickMode ? 'Tocá el mapa...' : user ? 'Reportar cartel' : 'Reportar'}
          </button>

          <button
            type="button"
            className={`btn chip ${appSettings.nearbyEnabled ? 'radius-on' : ''}`}
            onClick={() => setSettingsOpen(true)}
            title="Ajustes (radio de distancia, accesibilidad, chips y modo offline)"
            aria-label="Abrir ajustes"
          >
            <Settings size={13} />
          </button>

          <button
            type="button"
            className="btn chip"
            onClick={() => setDarkMode((d) => !d)}
            title="Cambiar tema claro/oscuro"
            aria-label="Cambiar tema"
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
              title={`Salir (${user.displayName || user.email || ''})`}
            >
              <LogOut size={12} /> {user.displayName?.split(' ')[0] || 'Cuenta'}
            </button>
          ) : (
            <button type="button" className="btn chip primary" onClick={handleManualSignIn}>
              <LogIn size={12} /> Ingresar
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
            El reloj de tu dispositivo difiere ~{Math.round(Math.abs(clockStatus.skewMs) / 60_000)} min de la hora
            oficial de Buenos Aires. Las reglas y recordatorios se calculan con hora oficial (ART).
          </span>
        </div>
      )}

      {authFallbackUrl && !user && (
        <div className="ribbon" style={{ background: 'rgba(37,99,235,0.14)' }}>
          <span>Para iniciar sesión con Google desde esta vista previa, abrí la app en tu navegador:</span>
          <a
            href={authFallbackUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="btn primary chip"
          >
            <ExternalLink size={12} /> Open in Browser to Sign In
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
              ⚠ Avenidas PROHIBIDAS desde {fmtArtShort(aveWindow.firstOnMs, liveNowMs)}
            </span>
          ) : !aveWindow.nowActive ? (
            <span className="badge temp">
              ⏱ Avenidas libres hasta {aveWindow.nextOnMs ? fmtArtShort(aveWindow.nextOnMs, liveNowMs) : 'próx. hábil'}
            </span>
          ) : (
            <span className="badge warn">Avenidas prohibidas ahora (7–21 h)</span>
          )}

          {medWindow.crossesIntoActive && medWindow.firstOnMs ? (
            <span className="badge warn">
              ⚠ Medido y Cajones arrancan {fmtArtShort(medWindow.firstOnMs, liveNowMs)} ({fmtDuration(medWindow.activeMins)} pagos)
            </span>
          ) : medWindow.nowActive ? (
            <span className="badge paid">
              Medido activo · {fmtDuration(medWindow.activeMins)} pagos
              {medWindow.firstOffMs ? ` (gratis ${fmtArtHM(medWindow.firstOffMs)})` : ''}
            </span>
          ) : (
            <span className="badge ok">
              Medido gratis toda tu estadía
              {tomorrowHolidayName
                ? ` · Mañana ${fmtArtDayTag(activeStartMs + 86_400_000)}: ${tomorrowHolidayName}`
                : ''}
            </span>
          )}

          {centroWindow.nowActive ? (
            <span
              className="badge info"
              title="Ley 5.786 prevé permiso REBAC (Lun–Vie 11–16 h), pero el GCBA mantiene actualmente la libre circulación sin trámite"
            >
              Centro Ley 5.786 (11–16 h · libre circ. vigente)
            </span>
          ) : centroWindow.crossesIntoActive && centroWindow.firstOnMs ? (
            <span
              className="badge info"
              title="Ley 5.786 prevé permiso REBAC (Lun–Vie 11–16 h), pero el GCBA mantiene actualmente la libre circulación sin trámite"
            >
              Centro Ley 5.786 desde {fmtArtShort(centroWindow.firstOnMs, liveNowMs)} (libre circ. vigente)
            </span>
          ) : null}

          {appSettings.offlineMode && (
            <span className="badge warn">
              <WifiOff size={11} /> Sin conexión
            </span>
          )}
        </div>

        <div className="bar-group">
          <a href="/privacy" target="_blank" rel="noopener noreferrer" style={{ color: 'var(--muted)', fontSize: 11 }}>
            Privacidad
          </a>
        </div>
      </div>

      {/* Main Workspace */}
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
            reportPickMode={Boolean(user && reportPickMode)}
            nearbyCenter={nearbyCenter}
            nearbyRadiusMeters={nearbyRadiusMeters}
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

          {/* Floating Layer Toggles + Quick Distance Filter */}
          <div className="map-floating-top">
            <div className="glass-box layer-bar">
              {appSettings.visibleLayerChips.includes('veredas') && (
                <button type="button" className={`btn chip ${layers.veredas ? 'on' : ''}`} onClick={() => toggleLayer('veredas')}>
                  <LayerSwatch
                    chip="veredas"
                    colorblindFriendly={appSettings.colorblindFriendly}
                    onlyMapillaryAlerts={layers.onlyMapillaryAlerts}
                    aveWindow={aveWindow}
                    medWindow={medWindow}
                  />
                  {LAYER_CHIP_LABELS.veredas}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('busZones') && (
                <button type="button" className={`btn chip ${layers.busZones ? 'on' : ''}`} onClick={() => toggleLayer('busZones')}>
                  <LayerSwatch chip="busZones" />
                  {LAYER_CHIP_LABELS.busZones}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('garages') && (
                <button type="button" className={`btn chip ${layers.garages ? 'on' : ''}`} onClick={() => toggleLayer('garages')}>
                  <LayerSwatch chip="garages" />
                  {LAYER_CHIP_LABELS.garages}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('cajones') && (
                <button type="button" className={`btn chip ${layers.cajones ? 'on' : ''}`} onClick={() => toggleLayer('cajones')}>
                  <LayerSwatch
                    chip="cajones"
                    colorblindFriendly={appSettings.colorblindFriendly}
                    cajWindow={cajWindow}
                  />
                  {LAYER_CHIP_LABELS.cajones}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('entornos') && (
                <button
                  type="button"
                  className={`btn chip ${layers.entornos ? 'on' : ''}`}
                  onClick={() => toggleLayer('entornos')}
                  title="Escuelas (±10 m / Sube y Baja), hospitales, comisarías/bomberos, pasos a nivel (±50 m), bocas de Subte, bancos y embajadas"
                >
                  <LayerSwatch chip="entornos" />
                  {LAYER_CHIP_LABELS.entornos}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('zonasRestringidas') && (
                <button
                  type="button"
                  className={`btn chip ${layers.zonasRestringidas ? 'on' : ''}`}
                  onClick={() => toggleLayer('zonasRestringidas')}
                  title="Área Ambiental Buenos Aires Centro (Ley 5.786, Lun–Vie 11–16 h), calles de convivencia/peatonales, carriles exclusivos y puentes/túneles"
                >
                  <LayerSwatch chip="zonasRestringidas" centroWindow={centroWindow} />
                  {LAYER_CHIP_LABELS.zonasRestringidas}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('extrasUrbanos') && (
                <button
                  type="button"
                  className={`btn chip ${layers.extrasUrbanos ? 'on' : ''}`}
                  onClick={() => toggleLayer('extrasUrbanos')}
                  title="Ferias barriales FIAB (con horario por día), decks gastronómicos otorgados y estaciones Ecobici sobre calzada"
                >
                  <LayerSwatch chip="extrasUrbanos" />
                  {LAYER_CHIP_LABELS.extrasUrbanos}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('mapillary') && (
                <button
                  type="button"
                  className={`btn chip ${layers.mapillary ? 'on' : ''}`}
                  onClick={() => toggleLayer('mapillary')}
                  title="Carteles viales detectados por visión artificial en fotos callejeras de Mapillary (desde 2023)"
                >
                  <LayerSwatch chip="mapillary" />
                  {LAYER_CHIP_LABELS.mapillary}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('ciclovias') && (
                <button type="button" className={`btn chip ${layers.ciclovias ? 'on' : ''}`} onClick={() => toggleLayer('ciclovias')}>
                  <LayerSwatch chip="ciclovias" />
                  {LAYER_CHIP_LABELS.ciclovias}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('metrobus') && (
                <button type="button" className={`btn chip ${layers.metrobus ? 'on' : ''}`} onClick={() => toggleLayer('metrobus')}>
                  <LayerSwatch chip="metrobus" />
                  {LAYER_CHIP_LABELS.metrobus}
                </button>
              )}
              {appSettings.visibleLayerChips.includes('community') && (
                <button
                  type="button"
                  className={`btn chip ${layers.community ? 'on' : ''}`}
                  onClick={() => toggleLayer('community')}
                  title="Cargar reportes comunitarios (bajo demanda)"
                >
                  <LayerSwatch chip="community" />
                  {LAYER_CHIP_LABELS.community}
                  {user && layers.community ? ` (${loadingReports ? '…' : reports.length})` : ''}
                </button>
              )}
              {user && layers.community && appSettings.visibleLayerChips.includes('community') && (
                <button
                  type="button"
                  className="btn chip"
                  disabled={loadingReports}
                  onClick={() => loadCommunityReports(true)}
                  title="Actualizar reportes comunitarios"
                  aria-label="Actualizar reportes comunitarios"
                >
                  <RefreshCw size={12} />
                </button>
              )}
              {appSettings.visibleLayerChips.includes('onlyMapillaryAlerts') && (
                <button
                  type="button"
                  className={`btn chip warn ${layers.onlyMapillaryAlerts ? 'on' : ''}`}
                  onClick={() => toggleLayer('onlyMapillaryAlerts')}
                  title="Mostrar solo cuadras donde Mapillary detectó un cartel de prohibido en una calle que GCBA marca libre"
                >
                  <LayerSwatch chip="onlyMapillaryAlerts" />
                  {LAYER_CHIP_LABELS.onlyMapillaryAlerts}
                </button>
              )}
              {(
                [
                  'delitoAutomotor',
                  'riesgoHidrico',
                  'cortesTransito',
                  'contenedores',
                  'playasPublicas',
                  'camarasControl',
                  'cargadoresEv',
                  'arboladoRiesgo',
                  'estadiosAcarreo',
                ] as const
              ).map((chipKey) =>
                appSettings.visibleLayerChips.includes(chipKey) ? (
                  <button
                    key={chipKey}
                    type="button"
                    className={`btn chip ${layers[chipKey] ? 'on' : ''}`}
                    onClick={() => toggleLayer(chipKey)}
                  >
                    <LayerSwatch chip={chipKey} />
                    {LAYER_CHIP_LABELS[chipKey]}
                  </button>
                ) : null,
              )}
              <label
                className={`btn chip ${appSettings.nearbyEnabled ? 'radius-on' : ''}`}
                style={{ gap: 3, padding: '2px 6px' }}
                title="Mostrar solo capas dentro de una distancia máxima"
              >
                <Compass size={11} />
                <select
                  aria-label="Filtrar por distancia"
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
                    Radio: Todo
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
            appSettings.nearbyEnabled ||
            layers.community) && (
            <div className="glass-box map-legend">
              <button
                type="button"
                className="btn chip"
                onClick={() => setLegendOpen((v) => !v)}
                aria-expanded={legendOpen}
                title={legendOpen ? 'Ocultar referencias' : 'Mostrar referencias del mapa'}
                style={{ padding: '2px 7px', fontSize: 10.5 }}
              >
                {legendOpen ? <ChevronDown size={11} /> : <ChevronUp size={11} />}
                Leyenda
              </button>
              {legendOpen && (
                <>
                  {layers.veredas && layers.onlyMapillaryAlerts && (
                    <span>
                      <i className="swatch dashed" style={{ color: '#f97316' }} /> ⚠ Cuadra con cartel Mapillary
                    </span>
                  )}
                  {layers.veredas && !layers.onlyMapillaryAlerts && (
                    <>
                      <span>
                        <i
                          className="swatch"
                          style={{ background: appSettings.colorblindFriendly ? '#0072b2' : '#10b981' }}
                        />{' '}
                        Libre 24 h
                      </span>
                      {(!aveWindow.nowActive || !medWindow.nowActive) && (
                        <span>
                          <i
                            className="swatch dashed"
                            style={{ color: appSettings.colorblindFriendly ? '#56b4e9' : '#84cc16' }}
                          />{' '}
                          Libre temporal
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
                          Av. 7–21 h
                        </span>
                      ) : null}
                      {medWindow.nowActive ? (
                        <>
                          <span>
                            <i className="swatch" style={{ background: '#3b82f6' }} /> Simple
                          </span>
                          <span>
                            <i
                              className="swatch"
                              style={{ background: appSettings.colorblindFriendly ? '#cc79a7' : '#8b5cf6' }}
                            />{' '}
                            Progresiva
                          </span>
                        </>
                      ) : medWindow.crossesIntoActive && medWindow.firstOnMs ? (
                        <span>
                          <i className="swatch dashed" style={{ color: '#c026d3' }} /> ⚠ Medido{' '}
                          {fmtArtShort(medWindow.firstOnMs, liveNowMs)}
                        </span>
                      ) : null}
                      <span>
                        <i
                          className="swatch"
                          style={{ background: appSettings.colorblindFriendly ? '#d55e00' : '#ef4444' }}
                        />{' '}
                        Prohibido 24 h
                      </span>
                    </>
                  )}
                  {layers.busZones && (
                    <span>
                      <i className="swatch" style={{ background: '#be123c', border: '1px solid #fde047' }} /> Parada ±10m
                    </span>
                  )}
                  {layers.ciclovias && (
                    <span>
                      <i className="swatch dashed" style={{ color: '#06b6d4' }} /> Ciclovía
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
                      Cajón/Taxi
                    </span>
                  )}
                  {layers.entornos && (
                    <span>
                      <i className="swatch dot" style={{ background: '#d97706', border: '1.5px solid #fde047' }} /> Entornos (E/+/!/X/S/$/D)
                    </span>
                  )}
                  {layers.zonasRestringidas && (
                    <span>
                      <i
                        className="swatch dashed"
                        style={{ color: centroWindow.nowActive ? '#e11d48' : '#a855f7' }}
                      />{' '}
                      Centro/Peat.
                    </span>
                  )}
                  {layers.extrasUrbanos && (
                    <>
                      <span>
                        <i className="swatch dashed" style={{ color: '#e11d48' }} /> Ferias FIAB
                      </span>
                      <span>
                        <i className="swatch dot" style={{ background: '#b45309' }} /> Decks/Bici
                      </span>
                    </>
                  )}
                  {layers.garages && (
                    <span>
                      <i className="swatch dot" style={{ background: '#0284c7' }} /> Garage pago
                    </span>
                  )}
                  {layers.mapillary && (
                    <span>
                      <i className="swatch dot" style={{ background: '#f97316' }} /> Cartel calle
                    </span>
                  )}
                  {appSettings.nearbyEnabled && (
                    <span>
                      <i className="swatch dashed" style={{ color: '#0ea5e9' }} /> Radio ≤{' '}
                      {fmtRadiusShort(appSettings.nearbyRadiusMeters)}
                    </span>
                  )}
                  {layers.community && (
                    <span>
                      <i className="swatch dot" style={{ background: '#e11d48', border: '1.5px solid #fef08a' }} /> Reporte
                    </span>
                  )}
                  {layers.delitoAutomotor && (
                    <span>
                      <LayerSwatch chip="delitoAutomotor" /> Delito automotor ({isNightTime ? 'noche 20–05 h' : 'día 06–19 h'})
                    </span>
                  )}
                  {layers.riesgoHidrico && (
                    <span>
                      <LayerSwatch chip="riesgoHidrico" /> Zona inundable / anegamiento
                    </span>
                  )}
                  {layers.cortesTransito && (
                    <span>
                      <LayerSwatch chip="cortesTransito" /> Obras / cortes viales
                    </span>
                  )}
                  {layers.contenedores && (
                    <span>
                      <LayerSwatch chip="contenedores" /> Contenedores (z15+: gris húmedo · verde recicl.)
                    </span>
                  )}
                  {layers.playasPublicas && (
                    <span>
                      <LayerSwatch chip="playasPublicas" /> Playa pública concesionada
                    </span>
                  )}
                  {layers.camarasControl && (
                    <span>
                      <LayerSwatch chip="camarasControl" /> Cámara de control / fotomulta
                    </span>
                  )}
                  {layers.cargadoresEv && (
                    <span>
                      <LayerSwatch chip="cargadoresEv" /> Cargador eléctrico (EV)
                    </span>
                  )}
                  {layers.arboladoRiesgo && (
                    <span>
                      <LayerSwatch chip="arboladoRiesgo" /> Arbolado gran porte (ramas/viento)
                    </span>
                  )}
                  {layers.estadiosAcarreo && (
                    <span>
                      <LayerSwatch chip="estadiosAcarreo" /> Estadios (±320 m) · Playas de acarreo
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
              {drawerCollapsed ? 'Ver detalles y Blinkay' : 'Ocultar panel'}
            </button>
          </div>

          {/* Active Parked Car Card */}
          {activeSession && (
            <div className="card" style={{ borderColor: 'rgba(37,99,235,0.55)', background: 'rgba(37,99,235,0.06)' }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
                <strong style={{ fontSize: 13, display: 'flex', alignItems: 'center', gap: 6 }}>
                  <Car size={15} color="#2563eb" /> Dónde estacioné
                </strong>
                <div style={{ display: 'flex', gap: 4 }}>
                  <button
                    type="button"
                    className="btn chip"
                    onClick={() => mapHandleRef.current?.flyTo(activeSession.lng, activeSession.lat, 17)}
                  >
                    <MapPin size={12} /> Ir
                  </button>
                  <button
                    type="button"
                    className="btn chip danger"
                    onClick={async () => {
                      const fb = await ensureFirebaseReady();
                      const removedId = activeSession.id;
                      await fb.clearParkingSession(removedId);
                      setSessions((prev) => prev.filter((s) => s.id !== removedId));
                    }}
                    title="Quitar estacionamiento guardado"
                  >
                    <Trash2 size={12} />
                  </button>
                </div>
              </div>
              <div style={{ fontSize: 12, fontWeight: 600, marginTop: 4 }}>
                {activeSession.street} {activeSession.altura}
                {activeSession.barrio ? ` · ${activeSession.barrio}` : ''}
              </div>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginTop: 2 }}>
                Desde {fmtArtShort(activeSession.parkedAtMs, liveNowMs)} ({activeSession.stayHours} h)
                {activeSession.nextChangeMs > 0
                  ? ` · Próx. cambio: ${fmtArtShort(activeSession.nextChangeMs, liveNowMs)}`
                  : ' · Sin vencimiento 24 h'}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, marginTop: 6 }}>
                {activeSession.nextChangeMs > 0 && (
                  <button
                    type="button"
                    className="btn chip"
                    onClick={() => {
                      downloadParkingReminderIcs({
                        street: activeSession.street,
                        altura: activeSession.altura,
                        barrio: activeSession.barrio,
                        targetMs: activeSession.nextChangeMs,
                        leadMin: activeSession.reminderLeadMin,
                        isMetered: activeSession.rule === 5 || activeSession.rule === 6,
                        blinkayAddress: activeSession.blinkayAddress,
                      });
                      pushToast(
                        '📅 Alarma .ics descargada',
                        `Abrí el archivo para agendar el aviso ${activeSession.reminderLeadMin} min antes en tu calendario nativo (funciona aun con el navegador cerrado).`,
                        'ok',
                      );
                    }}
                  >
                    <CalendarPlus size={12} /> Agendar alarma (.ics)
                  </button>
                )}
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
                    <Copy size={12} /> Copiar &ldquo;{activeSession.blinkayAddress}&rdquo; y abrir Blinkay
                  </button>
                )}
              </div>
              <div style={{ marginTop: 8 }}>
                <StreetInspectBar
                  lat={activeSession.lat}
                  lng={activeSession.lng}
                  address={formatCabaAddress(activeSession.street, activeSession.altura)}
                  caption="Ver dónde dejaste el auto:"
                  onCopied={handleCopiedField}
                />
              </div>
            </div>
          )}

          {/* Selection Inspector */}
          <div className="card">
            {!selected ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                <strong style={{ fontSize: 14 }}>Tocá cualquier cuadra del mapa</strong>
                <p style={{ margin: 0, fontSize: 12, color: 'var(--muted)', lineHeight: 1.45 }}>
                  Hacé zoom (z13+) para ver las <strong>~50.400 veredas de CABA</strong> coloreadas según la hora oficial
                  de Buenos Aires y tu estadía. También podés inspeccionar <strong>entornos</strong> (escuelas/Sube y Baja,
                  hospitales, comisarías, pasos a nivel ±50 m, subte, bancos, embajadas), <strong>Área Ambiental Centro</strong>,
                  ferias FIAB, decks, Ecobici, paradas (±10 m), garajes y carteles callejeros.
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
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {p.lado === 'I'
                            ? 'Vereda · Mano izq.'
                            : p.lado === 'D'
                              ? 'Vereda · Mano der.'
                              : 'Vereda CABA'}
                        </strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {[formatCabaAddress(p.calle, p.alt) || 'Cuadra CABA', formatCabaBarrio(p.barrio) || 'CABA']
                            .filter(Boolean)
                            .join(' · ')}
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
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
                      <div style={{ fontWeight: 700, fontSize: 12, color: ev.color }}>{ev.headline}</div>
                      <div style={{ fontSize: 11, marginTop: 4, lineHeight: 1.4 }}>{ev.detail}</div>
                    </div>

                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                      <button
                        type="button"
                        className="btn primary"
                        disabled={savingParking}
                        onClick={() => handleParkHere({ props: p, lngLat: selected.lngLat })}
                      >
                        <Car size={13} /> {savingParking ? 'Guardando...' : 'Estacioné acá'}
                      </button>
                      {isMed && (
                        <button
                          type="button"
                          className="btn"
                          onClick={() => handleCopyBlinkay(blinkayAddr, `${p.calle} ${p.alt}`)}
                        >
                          <Copy size={13} /> Blinkay: {blinkayAddr}
                        </button>
                      )}
                      <button
                        type="button"
                        className="btn"
                        disabled={!user}
                        title={
                          user
                            ? 'Reportar un cartel o cambio en esta cuadra'
                            : 'Iniciá sesión con Google para reportar carteles'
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
                        {user ? 'Reportar cartel' : 'Iniciá sesión para reportar'}
                      </button>
                    </div>

                    <div>
                      <div className="kv-row">
                        <span>Regla base</span>
                        <strong>{RULE_LABELS[p.rule]}</strong>
                      </div>
                      {!p.alt && (
                        <div className="kv-row">
                          <span>Altura GCBA</span>
                          <strong>Sin numeración en esta acera (tramo frente a plaza, vía o puente)</strong>
                        </div>
                      )}
                      {convVal > 0 && (
                        <div className="kv-row">
                          <span>Tipo de vía</span>
                          <strong style={{ color: '#a855f7' }}>
                            {convVal === 2
                              ? 'Calle peatonal (Art. 7.1.9 inc. a)'
                              : convVal === 3
                                ? 'Calle de convivencia · solo dársenas demarcadas'
                                : 'Calle de convivencia (prohib. 24 h salvo dársenas)'}
                          </strong>
                        </div>
                      )}
                      <div className="kv-row">
                        <span>Paradas colectivo en cuadra</span>
                        <strong style={{ color: p.bus > 0 ? '#e11d48' : undefined }}>
                          {p.bus > 0 ? `${p.bus} (prohibido ±10 m)` : '0'}
                        </strong>
                      </div>
                      <div className="kv-row">
                        <span>Cajones Azules · Carteles calle</span>
                        <strong>
                          {p.caj} · {p.mnp} prohib. / {p.mcic} ciclovía
                        </strong>
                      </div>
                      {p.mcnf === 2 && (
                        <div className="kv-row">
                          <span style={{ color: '#f97316', fontWeight: 600 }}>⚠ Alerta de verificación</span>
                          <strong style={{ color: '#f97316' }}>Cartel detectado en calle (Mapillary)</strong>
                        </div>
                      )}
                    </div>

                    {isMed && (
                      <div
                        style={{
                          borderRadius: 9,
                          padding: '7px 10px',
                          border: '1px solid rgba(59, 130, 246, 0.35)',
                          background: 'rgba(59, 130, 246, 0.08)',
                          fontSize: 11,
                          lineHeight: 1.4,
                        }}
                      >
                        <strong>Residentes registrados (radio 300 m):</strong> quienes viven en zona tarifada pueden
                        empadronar 1 vehículo vía MiBA para estacionar <strong>gratis</strong> en su radio.{' '}
                        <span style={{ color: 'var(--muted)' }}>
                          No reserva lugar exclusivo: cualquier conductor puede estacionar acá pagando por Blinkay.
                        </span>{' '}
                        <a
                          href="https://buenosaires.gob.ar/movilidad-e-infraestructura/movilidad/estacionamiento/beneficio-para-residentes"
                          target="_blank"
                          rel="noopener noreferrer"
                          style={{ color: 'var(--accent)', fontWeight: 600 }}
                        >
                          Ver beneficio GCBA ↗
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
                          ⚠ Restricciones cercanas en esta cuadra/zona
                        </strong>
                        {selected.contextAlerts.map((msg) => (
                          <div key={msg} style={{ fontSize: 11, lineHeight: 1.35 }}>
                            • {msg}
                          </div>
                        ))}
                      </div>
                    )}

                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={[formatCabaAddress(p.calle, p.alt), formatCabaBarrio(p.barrio)].filter(Boolean).join(' · ')}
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
                        <strong style={{ fontSize: 14 }}>Parada de colectivo (±10 m)</strong>
                        {busFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{busFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className="badge danger">PROHIBIDO ESTACIONAR 24 h (Art. 7.1.9)</span>
                      <span className={`badge ${vMeta.badgeClass}`}>{vMeta.label}</span>
                    </div>
                    <div className="kv-row">
                      <span>Líneas</span>
                      <strong>{bp.lineas || 'Sin detalle'}</strong>
                    </div>
                    <div className="kv-row">
                      <span>Corroboración</span>
                      <strong>{sourcesList.join(' · ') || 'GCBA (08/08/2019)'}</strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      {vMeta.detail}
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={busFormattedAddr}
                      caption="Corroborar parada en imágenes:"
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
                      caption="Ver acceso del garaje:"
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
                      caption="Ver demarcación en la calle:"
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
                      caption="Verificar señalización en el lugar:"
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
                          ? `Franja Ley 5.786 activa${centroWindow.firstOffMs ? ` (hasta ${fmtArtHM(centroWindow.firstOffMs)})` : ''}`
                          : centroWindow.crossesIntoActive && centroWindow.firstOnMs
                            ? `Franja Ley 5.786 desde ${fmtArtShort(centroWindow.firstOnMs, liveNowMs)}`
                            : `Fuera de franja 11–16 h${centroWindow.nextOnMs ? ` (próx. ${fmtArtShort(centroWindow.nextOnMs, liveNowMs)})` : ''}`}
                      </span>
                    </div>
                    <div className="kv-row">
                      <span>Horario legal (Ley 5.786)</span>
                      <strong>{selected.props.horario}</strong>
                    </div>
                    <div className="kv-row">
                      <span>Estado actual GCBA</span>
                      <strong>Sin restricción de ingreso (REBAC suspendido)</strong>
                    </div>
                    <div className="kv-row">
                      <span>Normativa</span>
                      <strong>{selected.props.ley}</strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      Por Ley 5.786, las calles internas del polígono requieren permiso REBAC de 11 a 16 h (gratuito para{' '}
                      <strong>residentes con cochera</strong>; no habilita a estacionar en calle). Sin embargo, el GCBA
                      mantiene actualmente la <strong>libre circulación sin trámite vigente</strong>. Las avenidas pasantes
                      (Corrientes, Córdoba, 9 de Julio, Av. de Mayo, Diagonales) siempre están habilitadas.{' '}
                      <a
                        href="https://buenosaires.gob.ar/tramites/permiso-de-ingreso-las-areas-peatonales"
                        target="_blank"
                        rel="noopener noreferrer"
                        style={{ color: 'var(--accent)', fontWeight: 600 }}
                      >
                        Ver aviso GCBA ↗
                      </a>
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={zonaSub || zonaTitle}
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
                    ? 'CARRIL EXCLUSIVO ACTIVO'
                    : aveWindow.crossesIntoActive && aveWindow.firstOnMs
                      ? `⚠ ACTIVO DESDE ${fmtArtShort(aveWindow.firstOnMs, liveNowMs)}`
                      : '⏱ FUERA DE FRANJA HÁBIL'
                  : vp.kind === 'puente_tunel'
                    ? 'PROHIBIDO ESTACIONAR Y DETENERSE 24 h'
                    : 'PROHIBIDO 24 h AMBAS ACERAS (SALVO DÁRSENAS)';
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
                      <span>Régimen</span>
                      <strong>{vp.horario}</strong>
                    </div>
                    <div className="kv-row">
                      <span>Normativa</span>
                      <strong>{vp.ley}</strong>
                    </div>
                    {vp.kind === 'convivencia' && (
                      <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                        En calles de convivencia está prohibido estacionar las 24 h sobre la calzada (sin cartel), salvo en dársenas expresamente demarcadas. En calles peatonales no se permite circular ni estacionar.
                      </div>
                    )}
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={via.subtitle || via.title}
                      caption="Ver dársenas y trazado actual:"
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
                      : `Feria Barrial · ${formattedExtraName}`
                    : 'Feria Barrial FIAB'
                  : formattedExtraName ||
                    (xp.kind === 'deck' ? 'Deck gastronómico en calzada' : 'Estación Ecobici en calzada');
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
                  ? formatFeriaWeeklyDay(feriaDow, xp.dia)
                  : xp.dia || '';
                const feriaScheduleLabel = isFeria
                  ? formatFeriaWeeklySchedule({
                      dow: feriaDow,
                      h0: feriaH0,
                      h1: feriaH1,
                      dia: xp.dia,
                      horario: xp.horario,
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
                          ? `FERIA ACTIVA AHORA${fWin.firstOffMs ? ` (hasta ${fmtArtHM(fWin.firstOffMs)})` : ''}`
                          : fWin.crossesIntoActive && fWin.firstOnMs
                            ? `⚠ FERIA ARRANCA EN TU ESTADÍA (${fmtArtShort(fWin.firstOnMs, liveNowMs)})`
                            : `✓ Sin feria en tu ventana (${feriaDayLabel})`}
                      </div>
                    ) : (
                      <div className="badge warn">
                        {xp.kind === 'deck' ? 'CALZADA OCUPADA POR DECK' : 'DÁRSENA ECOBICI EN CALZADA'}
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
                      onCopied={handleCopiedField}
                    />
                  </div>
                );
              })()
            ) : selected.type === 'mapillary' ? (
              (() => {
                const mlyFormattedAddr = [
                  formatCabaAddress(selected.props.calle, selected.props.altura),
                  formatCabaBarrio(selected.props.barrio),
                ]
                  .filter(Boolean)
                  .join(' · ');
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          Cartel en calle · {MLY_LABELS[selected.props.cat] || 'Cartel detectado'}
                        </strong>
                        {mlyFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{mlyFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div className="kv-row">
                      <span>Año · Rumbo · Desvío</span>
                      <strong>
                        {selected.props.yr} · {selected.props.dir}° · {selected.props.ang}°
                      </strong>
                    </div>
                    <StreetInspectBar
                      lat={selected.lngLat[1]}
                      lng={selected.lngLat[0]}
                      address={mlyFormattedAddr}
                      caption="Inspeccionar cartel en imágenes:"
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
                        <strong style={{ fontSize: 14 }}>{CATEGORY_LABELS[r.category]}</strong>
                        {reportFormattedAddr && (
                          <div style={{ fontSize: 11, color: 'var(--muted)' }}>{reportFormattedAddr}</div>
                        )}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div className="badge warn">Reporte comunitario · por {r.authorName}</div>
                    <div className="kv-row">
                      <span>Horario</span>
                      <strong>{r.schedule === '24h' ? '24 horas' : r.schedule === 'weekdays_7_21' ? 'Hábiles 7–21 h' : r.schedule === 'metered' ? 'Medido' : 'Otro'}</strong>
                    </div>
                    {r.note && <p style={{ margin: 0, fontSize: 12, color: 'var(--muted)' }}>{r.note}</p>}
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center' }}>
                      {user && user.uid === r.ownerId ? (
                        <>
                          <span className="badge info">
                            Tu reporte · 👍 {confirmLbl} · 👎 {goneLbl}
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
                              pushToast('Reporte eliminado', 'Tu reporte fue quitado del mapa.', 'info');
                            }}
                          >
                            <Trash2 size={12} /> Borrar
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
                            <ThumbsUp size={12} /> Sigue ahí ({confirmLbl})
                          </button>
                          <button
                            type="button"
                            className={`btn chip ${vc.mine === 'gone' ? 'danger' : ''}`}
                            disabled={vc.loading}
                            onClick={() => handleVote(r.id, 'gone')}
                          >
                            <ThumbsDown size={12} /> Ya no está ({goneLbl})
                          </button>
                        </>
                      )}
                    </div>
                    {isAdminUser && user && (
                      <Suspense fallback={null}>
                        <MapillaryValidationCard
                          report={r}
                          user={user}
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
                              pushToast('Reporte quitado (Admin)', 'El reporte fue eliminado tras moderación.', 'info');
                            } catch (err) {
                              pushToast(
                                'No se pudo quitar el reporte',
                                err instanceof Error ? err.message : 'Error de moderación.',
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
                  activeNiv >= 4 ? 'Incidencia muy alta' : activeNiv === 3 ? 'Incidencia alta' : activeNiv === 2 ? 'Incidencia moderada' : 'Incidencia baja';
                const badgeClass = activeNiv >= 4 ? 'danger' : activeNiv === 3 ? 'warn' : activeNiv === 2 ? 'warn' : 'ok';
                const barrio = formatCabaBarrio(dp.barrio);
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>Zona de Robo / Hurto Automotor</strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {barrio ? `${barrio} · ` : ''}Grilla 200 m ({dp.per || '2024–2025'})
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className={`badge ${badgeClass}`}>
                        {nivLabel} ({isNightTime ? 'horario nocturno' : 'horario diurno'})
                      </span>
                    </div>
                    <div className="kv-row">
                      <span>Casos totales ({dp.per || '2024–2025'})</span>
                      <strong>{dp.tot} hechos</strong>
                    </div>
                    <div className="kv-row">
                      <span>Día (06–19 h) / Noche (20–05 h)</span>
                      <strong>
                        {dp.dia} día · {dp.noc} noche
                      </strong>
                    </div>
                    <div className="kv-row">
                      <span>Modalidad</span>
                      <strong>
                        {dp.hurto} hurtos · {dp.robo} robos
                      </strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      Fuente oficial: Mapa del Delito GCBA (Datos Abiertos 2024–2025). Dato estadístico histórico orientativo; evitá dejar objetos a la vista.
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={barrio || 'CABA'} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'riesgo_hidrico' ? (
              (() => {
                const rp = selected.props;
                const isCrit = rp.kind === 'sector_critico';
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>{rp.nombre || 'Zona de Riesgo Hídrico'}</strong>
                        {rp.comuna && <div style={{ fontSize: 11, color: 'var(--muted)' }}>Comuna {rp.comuna} · CABA</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className={`badge ${isCrit ? 'danger' : 'warn'}`}>
                        {isCrit ? 'Sector crítico de anegamiento' : 'Cuenca / zona inundable'}
                      </span>
                      {climaSnapshot?.ok && (
                        <span className={`badge ${climaSnapshot.rainAlert ? 'danger' : 'ok'}`}>
                          {climaSnapshot.rainAlert
                            ? `🌧 Lluvia/alerta activa (${climaSnapshot.maxRain6h} mm/h)`
                            : `Clima CABA: sin lluvia intensa (${climaSnapshot.rainMm} mm)`}
                        </span>
                      )}
                    </div>
                    <div style={{ fontSize: 12, lineHeight: 1.4 }}>{rp.detalle}</div>
                    {Number(rp.sup_m2 || 0) > 0 && (
                      <div className="kv-row">
                        <span>Superficie de cuenca</span>
                        <strong>{(Number(rp.sup_m2) / 10_000).toFixed(1)} ha</strong>
                      </div>
                    )}
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      Evitá estacionar en zonas bajas o bocacalles anegables si hay pronóstico de tormenta o alerta del SMN.
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={rp.nombre} onCopied={handleCopiedField} />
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
                        <strong style={{ fontSize: 14 }}>{isLive ? 'Corte de Tránsito en Vivo' : 'Obra Vial / Tramo en Construcción'}</strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>{cleanStreet || cp.nombre}</div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge danger">{isLive ? 'API Transporte GCBA (en vivo)' : 'Obra vial registrada (OSM)'}</span>
                    {cp.detalle && (
                      <div className="kv-row">
                        <span>Detalle</span>
                        <strong>{cp.detalle}</strong>
                      </div>
                    )}
                    {cp.horario && (
                      <div className="kv-row">
                        <span>Estado</span>
                        <strong>{cp.horario}</strong>
                      </div>
                    )}
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanStreet || cp.nombre} onCopied={handleCopiedField} />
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
                          {isVerde ? 'Contenedor Verde (Reciclables)' : 'Contenedor de Residuos en Calzada'}
                        </strong>
                        {sub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{sub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge warn">Ocupa ~2–3 m de cordón · no obstruir descarga</span>
                    {kp.eq && (
                      <div className="kv-row">
                        <span>Tipo de carga</span>
                        <strong>{kp.eq}</strong>
                      </div>
                    )}
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      Dejá margen suficiente para la maniobra del camión recolector y evitar roces o multas por obstrucción. Fuente: GCBA Higiene Urbana.
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || sub} onCopied={handleCopiedField} />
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
                        <strong style={{ fontSize: 14 }}>{pp.nombre || 'Playa Pública Concesionada'}</strong>
                        {sub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{sub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge ok">Playa pública concesionada GCBA</span>
                    {pp.tipo && (
                      <div className="kv-row">
                        <span>Modalidad</span>
                        <strong>{pp.tipo}</strong>
                      </div>
                    )}
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || pp.nombre} onCopied={handleCopiedField} />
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
                        <strong style={{ fontSize: 14 }}>Cámara Fija de Control Vehicular</strong>
                        {cleanAddr && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{cleanAddr}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className="badge danger">{cm.tipo || 'Fiscalización electrónica'}</span>
                    {cm.id && (
                      <div className="kv-row">
                        <span>Equipo GCBA</span>
                        <strong>{cm.id}</strong>
                      </div>
                    )}
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      Punto oficial con fiscalización electrónica (mal estacionamiento, carriles exclusivos, senda peatonal o velocidad). Fuente: GCBA Tránsito.
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || cm.id} onCopied={handleCopiedField} />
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
                        <strong style={{ fontSize: 14 }}>{evp.nombre || 'Cargador Eléctrico (EV)'}</strong>
                        {sub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{sub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className="badge ok">⚡ {evp.op || 'Red EV'}</span>
                      {evp.acceso && <span className="badge temp">{evp.acceso}</span>}
                    </div>
                    {evp.conn && (
                      <div className="kv-row">
                        <span>Conectores / Potencia</span>
                        <strong>{evp.conn}</strong>
                      </div>
                    )}
                    {evp.horas && (
                      <div className="kv-row">
                        <span>Horario</span>
                        <strong>{evp.horas}</strong>
                      </div>
                    )}
                    {evp.cap && (
                      <div className="kv-row">
                        <span>Puestos de carga</span>
                        <strong>{evp.cap}</strong>
                      </div>
                    )}
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      Catálogo EV Baquía extendido (OpenStreetMap + red pública CABA). Confirmá disponibilidad y conector en la app del operador.
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || evp.nombre} onCopied={handleCopiedField} />
                  </div>
                );
              })()
            ) : selected.type === 'arbolado_riesgo' ? (
              (() => {
                const ap = selected.props;
                const niv = Number(ap.niv || 1);
                const nivLabel =
                  niv >= 5
                    ? 'Nivel 5/5 · Arbolado extremo / gran porte'
                    : niv === 4
                      ? 'Nivel 4/5 · Arbolado muy denso'
                      : niv === 3
                        ? 'Nivel 3/5 · Arbolado denso'
                        : niv === 2
                          ? 'Nivel 2/5 · Arbolado moderado'
                          : 'Nivel 1/5 · Arbolado bajo';
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>Arbolado Lineal de Gran Porte</strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          {ap.com ? `Comuna ${ap.com} · ` : ''}Celda 140 m (árboles ≥ 12 m o DAP ≥ 45 cm)
                        </div>
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      <span className={`badge ${niv >= 4 ? 'warn' : 'ok'}`}>{nivLabel}</span>
                      {climaSnapshot?.ok && (
                        <span className={`badge ${climaSnapshot.windAlert ? 'danger' : 'ok'}`}>
                          {climaSnapshot.windAlert
                            ? `💨 Ráfagas fuertes (${climaSnapshot.gustKmh} km/h) · riesgo de ramas`
                            : `Viento CABA: ${climaSnapshot.windKmh} km/h (ráf. ${climaSnapshot.gustKmh} km/h)`}
                        </span>
                      )}
                    </div>
                    <div className="kv-row">
                      <span>Ejemplares grandes</span>
                      <strong>{ap.cnt} árboles</strong>
                    </div>
                    <div className="kv-row">
                      <span>Altura máxima / Especie</span>
                      <strong>
                        {ap.max_h} m · {ap.esp}
                      </strong>
                    </div>
                    <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                      Útil para buscar sombra en días calurosos y evitar caída de ramas ante alertas de viento fuerte o granizo del SMN. Fuente: GCBA Arbolado.
                    </div>
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={`Arbolado ${ap.esp}`} onCopied={handleCopiedField} />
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
                          {isPlaya ? ea.nombre : ea.kind === 'estadio_zona' ? ea.nombre : `Estadio / Polo de Eventos: ${ea.nombre}`}
                        </strong>
                        {sub && <div style={{ fontSize: 11, color: 'var(--muted)' }}>{sub}</div>}
                      </div>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <span className={`badge ${isPlaya ? 'danger' : 'warn'}`}>
                      {isPlaya ? 'Playa Oficial de Acarreo GCBA (24 h)' : 'Zona de eventos masivos (±320 m)'}
                    </span>
                    {ea.horario && (
                      <div className="kv-row">
                        <span>{isPlaya ? 'Atención y contacto' : 'Operativos'}</span>
                        <strong>{ea.horario}</strong>
                      </div>
                    )}
                    {isPlaya && (
                      <div style={{ fontSize: 11, color: 'var(--muted)', lineHeight: 1.4 }}>
                        Para retirar un vehículo acarreado llevá DNI, licencia, cédula (o autorizado) y seguro al día. Consultá primero por patente en &ldquo;Dónde está mi auto&rdquo; (buenosaires.gob.ar) o WhatsApp +54 11 4025-9298.
                      </div>
                    )}
                    <StreetInspectBar lat={selected.lngLat[1]} lng={selected.lngLat[0]} address={cleanAddr || ea.nombre} onCopied={handleCopiedField} />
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
                {remEnabled ? <Bell size={13} /> : <BellOff size={13} />} Recordatorio configurable
              </label>
              <div style={{ display: 'flex', gap: 4 }}>
                {remEnabled && reminderPreview && (
                  <button
                    type="button"
                    className="btn chip"
                    title="Agendar alarma offline en tu calendario nativo (.ics)"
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
                      });
                      pushToast(
                        '📅 Alarma .ics lista',
                        `Abrí el archivo para agendar el aviso ${remLeadMin} min antes (funciona aun con la app cerrada).`,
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
                      pushToast('Recordatorio desactivado', 'Activalo para recibir avisos previos al cambio horario.', 'info');
                      return;
                    }
                    if (!reminderPreview) {
                      pushToast('Sin cambios próximos', 'La ventana actual no tiene vencimiento inmediato.', 'ok');
                      return;
                    }
                    const fireTxt = fmtArtShort(
                      Math.max(activeStartMs, reminderPreview.atMs - remLeadMin * 60_000),
                      liveNowMs,
                    );
                    playReminderFeedback(appSettings.soundAlerts, appSettings.hapticAlerts);
                    pushToast(
                      `🔔 Vista previa (${fireTxt})`,
                      `${reminderPreview.title}: en ${remLeadMin} min cambia el régimen (${fmtArtShort(reminderPreview.atMs, liveNowMs)}).`,
                      reminderPreview.isMed ? 'warn' : 'danger',
                      reminderPreview.isMed ? 'https://webapp.blinkay.app/' : undefined,
                      reminderPreview.isMed ? 'Abrir Blinkay' : undefined,
                    );
                  }}
                >
                  Probar aviso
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
                  value={remLeadMin}
                  onChange={(e) => setRemLeadMin(Math.max(5, Math.min(720, Number(e.target.value) || 30)))}
                />
                <span style={{ fontSize: 11, color: 'var(--muted)' }}>min antes</span>
              </div>

              <div className="card muted" style={{ padding: '7px 9px', fontSize: 11 }}>
                {!remEnabled ? (
                  <span style={{ color: 'var(--muted)' }}>Desactivado. Habilitalo según tu actividad.</span>
                ) : reminderPreview ? (
                  <>
                    <strong>
                      Aviso: {fmtArtShort(Math.max(activeStartMs, reminderPreview.atMs - remLeadMin * 60_000), liveNowMs)}
                    </strong>{' '}
                    ({remLeadMin} min antes de {reminderPreview.title} · {fmtArtShort(reminderPreview.atMs, liveNowMs)}).
                  </>
                ) : (
                  <span style={{ color: '#10b981' }}>✓ Sin vencimiento horario inminente.</span>
                )}
              </div>
            </div>
          </div>

          {/* Blinkay Real-Window Cost & Direct Links */}
          <div className="card">
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 6 }}>
              <strong style={{ fontSize: 12 }}>Estacionamiento Medido (Blinkay)</strong>
              <span className={`badge ${medWindow.nowActive ? 'paid' : medWindow.crossesIntoActive ? 'warn' : 'ok'}`}>
                {medWindow.nowActive
                  ? medWindow.firstOffMs
                    ? `Pago hasta ${fmtArtHM(medWindow.firstOffMs)}`
                    : 'Vigente ahora'
                  : medWindow.crossesIntoActive && medWindow.firstOnMs
                    ? `⚠ Arranca ${fmtArtShort(medWindow.firstOnMs, liveNowMs)}`
                    : 'Gratis en tu estadía'}
              </span>
            </div>

            <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 8 }}>
              {medWindow.activeMins > 0
                ? `Tiempo pago en tu estadía de ${stayHours} h: ${fmtDuration(medWindow.activeMins)}.`
                : `Estadía de ${stayHours} h fuera de franja paga (Lun–Vie 8–20 / Sáb 8–13).`}
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
              <div className="card muted" style={{ padding: 8 }}>
                <div style={{ fontSize: 10, color: 'var(--muted)' }}>Tarifa Simple</div>
                <div style={{ fontSize: 17, fontWeight: 800, color: '#3b82f6' }}>
                  ${blinkayCost.simple.toLocaleString('es-AR')}
                </div>
                <div style={{ fontSize: 10, color: 'var(--muted)' }}>$1.000/h fija</div>
              </div>
              <div className="card muted" style={{ padding: 8, borderColor: 'rgba(139,92,246,0.4)' }}>
                <div style={{ fontSize: 10, color: 'var(--muted)' }}>Tarifa Progresiva</div>
                <div style={{ fontSize: 17, fontWeight: 800, color: '#8b5cf6' }}>
                  ${blinkayCost.progresiva.toLocaleString('es-AR')}
                </div>
                <div style={{ fontSize: 10, color: 'var(--muted)' }}>{blinkayCost.progresivaSteps}</div>
              </div>
            </div>

            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginTop: 8, paddingTop: 8, borderTop: '1px solid var(--border)' }}>
              <span style={{ fontSize: 11, color: 'var(--muted)' }}>Abrir Blinkay:</span>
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
              <strong>Residentes registrados (MiBA):</strong> estacionan gratis en un radio de 300 m de su domicilio (no
              reserva lugar fijo; no residentes pagan en Blinkay).{' '}
              <a
                href="https://buenosaires.gob.ar/movilidad-e-infraestructura/movilidad/estacionamiento/beneficio-para-residentes"
                target="_blank"
                rel="noopener noreferrer"
                style={{ color: 'var(--accent)', fontWeight: 600 }}
              >
                Requisitos GCBA ↗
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
          aria-label="Vincular cuenta Google con Baquía Estacionar Android"
        >
          <div className="modal-card" style={{ maxWidth: 420 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10 }}>
              <div>
                <strong style={{ fontSize: 15 }}>Vincular cuenta Google</strong>
                <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                  Baquía Estacionar Android · retorno automático 1-tap
                </div>
              </div>
              <button
                type="button"
                className="btn chip"
                onClick={() => setMobileLoginOpen(false)}
                aria-label="Cerrar"
              >
                <X size={14} />
              </button>
            </div>

            {!user || user.isAnonymous ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                <p style={{ margin: 0, fontSize: 13, color: 'var(--muted)', lineHeight: 1.45 }}>
                  Iniciá sesión con tu cuenta de Google acá y volverás automáticamente a Baquía Estacionar en Android sin copiar ningún código.
                </p>
                <button
                  type="button"
                  className="btn primary"
                  disabled={mobileLinkBusy}
                  onClick={async () => {
                    const authCtx = await ensureSignedIn();
                    if (!authCtx) return;
                    mobileAutoRedirectedRef.current = true;
                    setMobileLinkBusy(true);
                    try {
                      const res = await authCtx.fb.requestMobileLinkCode();
                      setMobileLinkCode(res.code);
                      if (typeof window !== 'undefined') {
                        window.location.href = `baquiaparking://auth?code=${encodeURIComponent(res.code)}`;
                      }
                    } catch (err) {
                      mobileAutoRedirectedRef.current = false;
                      pushToast(
                        'No se pudo vincular',
                        err instanceof Error ? err.message : 'Intentá nuevamente.',
                        'danger',
                      );
                    } finally {
                      setMobileLinkBusy(false);
                    }
                  }}
                >
                  <LogIn size={14} /> Iniciar sesión con Google y volver a la app
                </button>
              </div>
            ) : (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                <div style={{ fontSize: 13, color: 'var(--muted)' }}>
                  Sesión iniciada como <strong>{user.displayName || user.email}</strong>.
                </div>
                {mobileLinkCode ? (
                  <>
                    <a
                      href={`baquiaparking://auth?code=${encodeURIComponent(mobileLinkCode)}`}
                      className="btn primary"
                      style={{ textAlign: 'center', textDecoration: 'none', justifyContent: 'center' }}
                    >
                      Volver automáticamente a Baquía Estacionar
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
                        <div style={{ fontSize: 10, color: 'var(--muted)' }}>Código de respaldo (5 min)</div>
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
                            'Código copiado',
                            'Pegalo en Baquía Estacionar Android si no volvió automáticamente.',
                            'ok',
                          );
                        }}
                      >
                        <Copy size={12} /> Copiar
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
                        const res = await fb.requestMobileLinkCode();
                        setMobileLinkCode(res.code);
                        if (typeof window !== 'undefined') {
                          window.location.href = `baquiaparking://auth?code=${encodeURIComponent(res.code)}`;
                        }
                      } catch (err) {
                        pushToast(
                          'No se pudo generar el código',
                          err instanceof Error ? err.message : 'Intentá nuevamente.',
                          'danger',
                        );
                      } finally {
                        setMobileLinkBusy(false);
                      }
                    }}
                  >
                    {mobileLinkBusy ? 'Conectando con la app…' : 'Continuar en Baquía Estacionar'}
                  </button>
                )}
              </div>
            )}
          </div>
        </div>
      )}

      {/* Local Settings & Guide Modal (lazy-loaded on demand) */}
      {settingsOpen && (
        <Suspense fallback={null}>
          <SettingsModal
            settings={appSettings}
            hasGps={Boolean(gpsCenter)}
            hasSearchAnchor={Boolean(searchAnchor)}
            isFullscreen={isFullscreen}
            onChange={updateAppSettings}
            onImportAll={handleImportPreferences}
            onToggleFullscreen={handleToggleFullscreen}
            onNotify={pushToast}
            onClose={() => setSettingsOpen(false)}
          />
        </Suspense>
      )}
    </div>
  );
}

export default App;
