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
  Copy,
  ExternalLink,
  Flag,
  LogIn,
  LogOut,
  MapPin,
  Moon,
  RefreshCw,
  Search,
  Sun,
  ThumbsDown,
  ThumbsUp,
  Trash2,
  X,
} from 'lucide-react';
import { ParkingMap, type ParkingMapHandle } from './components/ParkingMap';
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
  evalRegimeWindow,
  evaluateVeredaWindow,
  fmtArtHM,
  fmtArtShort,
  fmtDuration,
  normalizeStreetForBlinkay,
  toArtParts,
} from './core/parkingRules';
import {
  DEFAULT_CABA_VIEW,
  loadPreferences,
  savePreferencesPatch,
  type MapViewport,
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
  CATEGORY_LABELS,
  type BarrioIndexItem,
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

const DEFAULT_LAYERS: LayerVisibility = {
  veredas: true,
  busZones: true,
  garages: true,
  cajones: true,
  mapillary: true,
  ciclovias: true,
  metrobus: true,
  community: false,
  onlyMapillaryAlerts: false,
};

const MLY_LABELS: Record<string, string> = {
  no_parking: 'Prohibido estacionar ("E" tachada)',
  no_stopping: 'Prohibido estacionar y detenerse (doble cruz)',
  ciclovia_remapped: 'Ciclovía CABA (señal verificada)',
  parking_info: 'Cartel informativo Estacionamiento',
  disabled_parking: 'Espacio reservado discapacidad',
};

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
  const [authFallbackUrl, setAuthFallbackUrl] = useState<string | null>(null);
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

  // Apply dark mode class & persist user preferences locally (skip redundant mount write)
  const didMountThemeRef = useRef(false);
  useEffect(() => {
    document.documentElement.classList.toggle('dark', darkMode);
    if (!didMountThemeRef.current) {
      didMountThemeRef.current = true;
      return;
    }
    savePreferencesPatch({ darkMode });
  }, [darkMode]);

  const didMountPrefsRef = useRef(false);
  useEffect(() => {
    if (!didMountPrefsRef.current) {
      didMountPrefsRef.current = true;
      return;
    }
    savePreferencesPatch({ stayHours, remEnabled, remLeadMin });
  }, [stayHours, remEnabled, remLeadMin]);

  // Sync official server time on mount, throttle resync on visibilitychange (30m)
  useEffect(() => {
    let mounted = true;

    const doSync = async (forceInitial: boolean) => {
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
      hasPriorFirebaseSession().then((hasPrior) => {
        if (!active || !hasPrior) return;
        loadFirebaseClient().then((fb) => {
          if (active) attachFirebaseAuth(fb);
        });
      });
    };

    const win = typeof window !== 'undefined' ? window : undefined;
    if (win && typeof win.requestIdleCallback === 'function') {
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
  }, [attachFirebaseAuth]);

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

  // Save "Dónde estacioné" in Firestore (with deferred Google Sign-In)
  const handleParkHere = async (vereda: {
    props: {
      calle: string;
      alt: string;
      lado: 'I' | 'D' | '';
      barrio: string;
      rule: RuleCode;
      tar: '' | 'simple' | 'progresiva';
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

      const ev = evaluateVeredaWindow(vereda.props.rule, evalStartMs, stayHours, HOLIDAY_MAP);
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
            ? ` · Recordatorio ${remLeadMin} min antes (${fmtArtShort(ev.nextChangeMs - remLeadMin * 60_000, activeStartMs)}).`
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

  // Submit community SignReport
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
    setSubmittingReport(true);
    try {
      const authCtx = await ensureSignedIn();
      if (!authCtx) return;
      const created = await authCtx.fb.createSignReport(payload);
      setReports((prev) => {
        const next = [created, ...prev.filter((x) => x.id !== created.id)];
        if (prev.length > 0) authCtx.fb.updateSignReportsCache(next);
        else authCtx.fb.prependSignReportToCache(created);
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
      mapHandleRef.current?.flyTo(cachedHit.lng, cachedHit.lat, 16.5);
      return;
    }

    const nowMs = Date.now();
    if (nowMs < nominatimBackoffUntilRef.current) {
      if (barrioMatch) {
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
            mapHandleRef.current?.flyTo(lng, lat, 16.5);
            return;
          }
        }
      }
      if (barrioMatch) {
        mapHandleRef.current?.flyTo(barrioMatch.center[0], barrioMatch.center[1], 15);
      } else {
        pushToast('Sin resultados en CABA', `No encontramos "${q}" dentro de la Ciudad de Buenos Aires.`, 'info');
      }
    } catch (err) {
      if ((err as { name?: string })?.name === 'AbortError') return;
      if (barrioMatch) {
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
    if (k === 'community' && !layers.community && !user) {
      const authCtx = await ensureSignedIn();
      if (!authCtx) return;
      setLayers((prev) => ({ ...prev, community: true }));
      return;
    }
    setLayers((prev) => {
      const next = { ...prev, [k]: !prev[k] };
      if (k === 'onlyMapillaryAlerts' && next.onlyMapillaryAlerts) next.veredas = true;
      return next;
    });
    // Clear stale inspector selection if its layer was just turned off
    setSelected((cur) => {
      if (!cur) return null;
      if (k === 'veredas' && layers.veredas && cur.type === 'vereda') return null;
      if (k === 'busZones' && layers.busZones && cur.type === 'bus') return null;
      if (k === 'garages' && layers.garages && cur.type === 'garage') return null;
      if (k === 'cajones' && layers.cajones && cur.type === 'cajon') return null;
      if (k === 'mapillary' && layers.mapillary && cur.type === 'mapillary') return null;
      if (k === 'community' && layers.community && cur.type === 'report') return null;
      return cur;
    });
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
      setReportDraft(info);
    },
    [],
  );

  const handleMapMoveEnd = useCallback((view: MapViewport) => {
    savePreferencesPatch({ mapView: view });
  }, []);

  const handleMapGpsUpdate = useCallback((_lng: number, _lat: number, ts: number) => {
    const st = syncFromGpsTimestamp(ts);
    setClockStatus(st);
  }, []);

  const artStart = toArtParts(activeStartMs);
  const todayHolidayName = HOLIDAY_MAP.get(artStart.isoDate);
  const tomorrowIso = toArtParts(activeStartMs + 86_400_000).isoDate;
  const tomorrowHolidayName = HOLIDAY_MAP.get(tomorrowIso);

  // Memoize selected vereda evaluation & Blinkay normalization so reminderPreview & inspector share 1 computation
  const selectedVeredaRule = selected?.type === 'vereda' ? selected.props.rule : null;
  const selectedVeredaEval = useMemo(
    () =>
      selectedVeredaRule !== null
        ? evaluateVeredaWindow(selectedVeredaRule, evalStartMs, stayHours, HOLIDAY_MAP)
        : null,
    [selectedVeredaRule, evalStartMs, stayHours],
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
            onClick={() => setReportPickMode((v) => !v)}
            title="Reportar un cartel de estacionamiento tocando el mapa"
          >
            <Flag size={12} /> {reportPickMode ? 'Tocá el mapa...' : 'Reportar cartel'}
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
              ⚠ Avenidas PROHIBIDAS desde {fmtArtShort(aveWindow.firstOnMs, activeStartMs)}
            </span>
          ) : !aveWindow.nowActive ? (
            <span className="badge temp">
              ⏱ Avenidas libres hasta {aveWindow.nextOnMs ? fmtArtShort(aveWindow.nextOnMs, activeStartMs) : 'próx. hábil'}
            </span>
          ) : (
            <span className="badge warn">Avenidas prohibidas ahora (7–21 h)</span>
          )}

          {medWindow.crossesIntoActive && medWindow.firstOnMs ? (
            <span className="badge warn">
              ⚠ Medido y Cajones arrancan {fmtArtShort(medWindow.firstOnMs, activeStartMs)} ({fmtDuration(medWindow.activeMins)} pagos)
            </span>
          ) : medWindow.nowActive ? (
            <span className="badge paid">
              Medido activo · {fmtDuration(medWindow.activeMins)} pagos
              {medWindow.firstOffMs ? ` (gratis ${fmtArtHM(medWindow.firstOffMs)})` : ''}
            </span>
          ) : (
            <span className="badge ok">
              Medido gratis toda tu estadía
              {tomorrowHolidayName ? ` · Mañana: ${tomorrowHolidayName}` : ''}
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
            reports={reports}
            activeSession={activeSession}
            reportPickMode={reportPickMode}
            onSelectFeature={handleMapSelectFeature}
            onPickReportLocation={handleMapPickReportLocation}
            onMoveEnd={handleMapMoveEnd}
            onGpsUpdate={handleMapGpsUpdate}
            mapHandleRef={mapHandleRef}
          />

          {/* Floating Layer Toggles */}
          <div className="map-floating-top">
            <div className="glass-box layer-bar">
              <button type="button" className={`btn chip ${layers.veredas ? 'on' : ''}`} onClick={() => toggleLayer('veredas')}>
                Veredas
              </button>
              <button type="button" className={`btn chip ${layers.busZones ? 'on' : ''}`} onClick={() => toggleLayer('busZones')}>
                Paradas ±10m
              </button>
              <button type="button" className={`btn chip ${layers.garages ? 'on' : ''}`} onClick={() => toggleLayer('garages')}>
                Garajes (P)
              </button>
              <button type="button" className={`btn chip ${layers.cajones ? 'on' : ''}`} onClick={() => toggleLayer('cajones')}>
                Cajones/Taxis
              </button>
              <button type="button" className={`btn chip ${layers.mapillary ? 'on' : ''}`} onClick={() => toggleLayer('mapillary')}>
                Carteles IA
              </button>
              <button type="button" className={`btn chip ${layers.ciclovias ? 'on' : ''}`} onClick={() => toggleLayer('ciclovias')}>
                Ciclovías
              </button>
              <button type="button" className={`btn chip ${layers.metrobus ? 'on' : ''}`} onClick={() => toggleLayer('metrobus')}>
                Metrobus
              </button>
              <button
                type="button"
                className={`btn chip ${layers.community ? 'on' : ''}`}
                onClick={() => toggleLayer('community')}
                title="Cargar reportes comunitarios (bajo demanda)"
              >
                Comunidad{user && layers.community ? ` (${loadingReports ? '…' : reports.length})` : ''}
              </button>
              {user && layers.community && (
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
              <button
                type="button"
                className={`btn chip warn ${layers.onlyMapillaryAlerts ? 'on' : ''}`}
                onClick={() => toggleLayer('onlyMapillaryAlerts')}
              >
                ⚠ Solo alertas
              </button>
            </div>
          </div>

          {/* Floating Dynamic Legend */}
          <div className="glass-box map-legend">
            {layers.veredas && layers.onlyMapillaryAlerts && (
              <span>
                <i className="swatch dashed" style={{ color: '#f97316' }} /> ⚠ Cuadra con cartel IA
              </span>
            )}
            {layers.veredas && !layers.onlyMapillaryAlerts && (
              <>
                <span>
                  <i className="swatch" style={{ background: '#10b981' }} /> Libre 24 h
                </span>
                {(!aveWindow.nowActive || !medWindow.nowActive) && (
                  <span>
                    <i className="swatch dashed" style={{ color: '#84cc16' }} /> Libre temporal
                  </span>
                )}
                {aveWindow.crossesIntoActive && aveWindow.firstOnMs ? (
                  <span>
                    <i className="swatch dashed" style={{ color: '#f97316' }} /> ⚠ Av. {fmtArtHM(aveWindow.firstOnMs)}
                  </span>
                ) : aveWindow.nowActive ? (
                  <span>
                    <i className="swatch" style={{ background: '#f59e0b' }} /> Av. 7–21 h
                  </span>
                ) : null}
                {medWindow.nowActive ? (
                  <>
                    <span>
                      <i className="swatch" style={{ background: '#3b82f6' }} /> Simple
                    </span>
                    <span>
                      <i className="swatch" style={{ background: '#8b5cf6' }} /> Progresiva
                    </span>
                  </>
                ) : medWindow.crossesIntoActive && medWindow.firstOnMs ? (
                  <span>
                    <i className="swatch dashed" style={{ color: '#c026d3' }} /> ⚠ Medido {fmtArtHM(medWindow.firstOnMs)}
                  </span>
                ) : null}
                <span>
                  <i className="swatch" style={{ background: '#ef4444' }} /> Prohibido 24 h
                </span>
              </>
            )}
            {layers.busZones && (
              <span>
                <i className="swatch" style={{ background: '#be123c', border: '1px solid #fde047' }} /> Parada ±10m
              </span>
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
            {layers.community && (
              <span>
                <i className="swatch dot" style={{ background: '#e11d48', border: '1.5px solid #fef08a' }} /> Reporte
              </span>
            )}
          </div>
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
            </div>
          )}

          {/* Selection Inspector */}
          <div className="card">
            {!selected ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                <strong style={{ fontSize: 14 }}>Tocá cualquier cuadra del mapa</strong>
                <p style={{ margin: 0, fontSize: 12, color: 'var(--muted)', lineHeight: 1.45 }}>
                  Hacé zoom (z13+) para ver las <strong>50.407 veredas de CABA</strong> coloreadas según la hora oficial
                  de Buenos Aires y tu estadía. Podés inspeccionar paradas de colectivo (±10 m), garajes pagos, cajones
                  azules, carteles detectados y reportes comunitarios.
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
                const blinkayAddr = selectedVeredaBlinkayAddr;
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
                      <div>
                        <strong style={{ fontSize: 14 }}>
                          {p.calle} {p.alt}
                        </strong>
                        <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                          Vereda {p.lado === 'I' ? 'Izquierda' : 'Derecha'} · {p.barrio || 'CABA'}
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
                        onClick={() =>
                          setReportDraft({
                            lat: selected.lngLat[1],
                            lng: selected.lngLat[0],
                            street: p.calle,
                            altura: p.alt,
                            lado: p.lado,
                            barrio: p.barrio,
                          })
                        }
                      >
                        <Flag size={13} /> Reportar cartel
                      </button>
                    </div>

                    <div>
                      <div className="kv-row">
                        <span>Regla base</span>
                        <strong>{RULE_LABELS[p.rule]}</strong>
                      </div>
                      <div className="kv-row">
                        <span>Paradas colectivo en cuadra</span>
                        <strong style={{ color: p.bus > 0 ? '#e11d48' : undefined }}>
                          {p.bus > 0 ? `${p.bus} (prohibido ±10 m)` : '0'}
                        </strong>
                      </div>
                      <div className="kv-row">
                        <span>Cajones Azules · Carteles IA</span>
                        <strong>
                          {p.caj} · {p.mnp} prohib. / {p.mcic} ciclovía
                        </strong>
                      </div>
                      {p.mcnf === 2 && (
                        <div className="kv-row">
                          <span style={{ color: '#f97316', fontWeight: 600 }}>⚠ Alerta de verificación</span>
                          <strong style={{ color: '#f97316' }}>Cartel detectado en calle</strong>
                        </div>
                      )}
                    </div>
                  </div>
                );
              })()
            ) : selected.type === 'bus' ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <strong>Parada de Colectivo (±10 m)</strong>
                  <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                    <X size={13} />
                  </button>
                </div>
                <div className="badge danger">PROHIBIDO ESTACIONAR 24 h (Art. 7.1.9)</div>
                <div className="kv-row">
                  <span>Ubicación</span>
                  <strong>
                    {selected.props.calle} {selected.props.altura}
                  </strong>
                </div>
                <div className="kv-row">
                  <span>Líneas</span>
                  <strong>{selected.props.lineas || 'Sin detalle'}</strong>
                </div>
              </div>
            ) : selected.type === 'garage' ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <strong>{selected.props.nombre}</strong>
                  <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                    <X size={13} />
                  </button>
                </div>
                <div className="badge info">Estacionamiento Pago (Off-street)</div>
                <div className="kv-row">
                  <span>Dirección</span>
                  <strong>{selected.props.dir || '—'}</strong>
                </div>
                <div className="kv-row">
                  <span>Tipo</span>
                  <strong>{selected.props.tipo}</strong>
                </div>
                {selected.props.horas && (
                  <div className="kv-row">
                    <span>Horario</span>
                    <strong>{selected.props.horas}</strong>
                  </div>
                )}
              </div>
            ) : selected.type === 'cajon' ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <strong>
                    {selected.props.kind === 'carga_descarga'
                      ? 'Cajón Azul (Carga y Descarga)'
                      : selected.props.kind === 'parada_taxi'
                        ? 'Parada de Taxis'
                        : 'Cajón Exclusivo Motos'}
                  </strong>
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
                        ? `⚠ LIBRE AHORA · RESERVADO DESDE ${fmtArtShort(cajWindow.firstOnMs, activeStartMs)}`
                        : `⏱ LIBRE TEMPORAL (hasta ${cajWindow.nextOnMs ? fmtArtShort(cajWindow.nextOnMs, activeStartMs) : '08:00'})`}
                  </div>
                ) : (
                  <div className="badge danger">RESERVADO 24 h</div>
                )}
                <div className="kv-row">
                  <span>Ubicación</span>
                  <strong>{selected.props.label}</strong>
                </div>
                <div className="kv-row">
                  <span>Horario</span>
                  <strong>{selected.props.horario}</strong>
                </div>
              </div>
            ) : selected.type === 'mapillary' ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <strong>{MLY_LABELS[selected.props.cat] || 'Cartel detectado'}</strong>
                  <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                    <X size={13} />
                  </button>
                </div>
                <div className="kv-row">
                  <span>Cuadra asociada</span>
                  <strong>
                    {selected.props.calle} {selected.props.altura}
                  </strong>
                </div>
                <div className="kv-row">
                  <span>Año · Rumbo · Desvío</span>
                  <strong>
                    {selected.props.yr} · {selected.props.dir}° · {selected.props.ang}°
                  </strong>
                </div>
                <div style={{ fontSize: 11, color: 'var(--muted)', display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 6 }}>
                  <span>Detección vial: Mapillary (CC BY-SA 4.0)</span>
                  <a
                    href={`https://www.mapillary.com/app/?lat=${selected.lngLat[1].toFixed(6)}&lng=${selected.lngLat[0].toFixed(6)}&z=18`}
                    target="_blank"
                    rel="noopener noreferrer"
                    style={{ color: 'inherit', fontWeight: 600, display: 'inline-flex', alignItems: 'center', gap: 3 }}
                  >
                    Mapillary <ExternalLink size={11} />
                  </a>
                </div>
              </div>
            ) : selected.type === 'report' ? (
              (() => {
                const r = selected.report;
                const vc = votesByReport[r.id] || { confirm: 0, gone: 0, loading: true, loadedAtMs: 0 };
                const confirmLbl = vc.loading ? '…' : String(vc.confirm);
                const goneLbl = vc.loading ? '…' : String(vc.gone);
                const isAdminUser = Boolean(user?.email && user.email.toLowerCase() === ADMIN_EMAIL);
                return (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                      <strong>{CATEGORY_LABELS[r.category]}</strong>
                      <button type="button" className="btn chip" onClick={() => setSelected(null)}>
                        <X size={13} />
                      </button>
                    </div>
                    <div className="badge warn">Reporte comunitario · por {r.authorName}</div>
                    <div className="kv-row">
                      <span>Ubicación</span>
                      <strong>
                        {r.street} {r.altura} {r.barrio ? `(${r.barrio})` : ''}
                      </strong>
                    </div>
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
                      activeStartMs,
                    );
                    pushToast(
                      `🔔 Vista previa (${fireTxt})`,
                      `${reminderPreview.title}: en ${remLeadMin} min cambia el régimen (${fmtArtShort(reminderPreview.atMs, activeStartMs)}).`,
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
                      Aviso: {fmtArtShort(Math.max(activeStartMs, reminderPreview.atMs - remLeadMin * 60_000), activeStartMs)}
                    </strong>{' '}
                    ({remLeadMin} min antes de {reminderPreview.title} · {fmtArtShort(reminderPreview.atMs, activeStartMs)}).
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
                    ? `⚠ Arranca ${fmtArtHM(medWindow.firstOnMs)}`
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
          </div>
        </aside>
      </div>

      {/* Community Sign Report Modal (lazy-loaded on demand) */}
      {reportDraft && (
        <Suspense fallback={null}>
          <ReportModal
            initial={reportDraft}
            submitting={submittingReport}
            onClose={() => setReportDraft(null)}
            onSubmit={handleCreateReport}
          />
        </Suspense>
      )}
    </div>
  );
}

export default App;
