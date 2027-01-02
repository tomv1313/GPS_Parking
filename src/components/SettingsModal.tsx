import { useEffect, useRef, useState, type ChangeEvent } from 'react';
import {
  ArrowDown,
  ArrowUp,
  Bell,
  Car,
  ChevronRight,
  CloudDownload,
  CloudUpload,
  Compass,
  Copy,
  Download,
  ExternalLink,
  GripHorizontal,
  HelpCircle,
  Home,
  Maximize2,
  Minimize2,
  Music,
  Palette,
  Phone,
  RotateCcw,
  Save,
  Search,
  Settings,
  ShieldCheck,
  Sliders,
  Square,
  Target,
  Trash2,
  Upload,
  Volume2,
  WifiOff,
  X,
} from 'lucide-react';
import {
  ALL_LAYER_CHIP_KEYS,
  type LayerChipKey,
} from '../types/parking';
import {
  CABA_USEFUL_CONTACTS,
  formatCoordinates,
  localizeLayerChipLabel,
  t,
  type AppLang,
  type AppLanguagePreference,
  type CoordinateFormat,
} from '../core/i18n';
import {
  applyAlertProfile,
  exportPreferencesJson,
  isAlertProfileCustomized,
  parseImportedPreferencesEnvelope,
  resetAlertProfiles,
  saveAlertProfileConfig,
  type AlarmTone,
  type AlertProfile,
  type AlertProfilesMap,
  type DuringCallBehavior,
  type KeepScreenOnMode,
  type MapOrientation,
  type NearbyAnchorMode,
  type PreferredNavApp,
  type StoredPreferences,
  type ThemeModePref,
  type TtsAudioChannel,
  type UiScale,
  type UnitSystem,
  type VehicleProfile,
  type VibrationPattern,
} from '../core/preferences';
import { LayerSwatch } from './LayerSwatch';

export interface ParkingSettingsState {
  themeMode: ThemeModePref;
  amoledBlack: boolean;
  language: AppLanguagePreference;
  unitSystem: UnitSystem;
  keepScreenOnMode: KeepScreenOnMode;
  autoDimSeconds: number;
  preferredNavApp: PreferredNavApp;
  ttsSpeechRate: number;
  ttsVoiceName?: string;
  ttsAudioDucking: boolean;
  ttsAudioChannel: TtsAudioChannel;
  wifiOnlyHeavyDownloads: boolean;
  cacheMaxMb: number;
  nearbyEnabled: boolean;
  nearbyRadiusMeters: number;
  nearbyAnchor: NearbyAnchorMode;
  visibleLayerChips: LayerChipKey[];
  layerChipOrder: LayerChipKey[];
  uiScale: UiScale;
  highContrast: boolean;
  colorblindFriendly: boolean;
  highlightSelectedElement: boolean;
  reducedMotion: boolean;
  hapticAlerts: boolean;
  soundAlerts: boolean;
  alertProfile: AlertProfile;
  alertProfiles: AlertProfilesMap;
  alarmTone: AlarmTone;
  alarmToneUri?: string;
  alarmToneLabel?: string;
  alarmVolume: number;
  fadeInSeconds: number;
  vibrationPattern: VibrationPattern;
  vibrationOnly: boolean;
  pauseMusicOnAlarm: boolean;
  duringCallBehavior: DuringCallBehavior;
  snoozeMinutes: number;
  nightQuietModeEnabled: boolean;
  nightQuietStartHour: number;
  nightQuietEndHour: number;
  ttsAlerts: boolean;
  confirmFinishSession: boolean;
  stayHours: number;
  remEnabled: boolean;
  remLeadMin: number;
  escalatedReminders: boolean;
  secondaryLeadMin: number;
  nightBeforeAlertEnabled: boolean;
  nightBeforeAlertHour: number;
  btCarDisconnectReminder: boolean;
  btCarDeviceName?: string;
  promptParkingNotePhoto: boolean;
  autoOfferCalendarIcs: boolean;
  vehicleProfile: VehicleProfile;
  applyVehicleProfileToMap: boolean;
  preferFreeOverMetered: boolean;
  avoidNightCrimeZones: boolean;
  weatherRainAlertEnabled: boolean;
  weatherRainMinMm: number;
  weatherWindAlertEnabled: boolean;
  weatherWindMinKmh: number;
  blinkayBudgetAlertEnabled: boolean;
  blinkayMaxBudgetArs: number;
  residentMibaEnabled: boolean;
  residentMibaLat?: number;
  residentMibaLng?: number;
  residentMibaLabel?: string;
  coordinateFormat: CoordinateFormat;
  mapOrientation: MapOrientation;
  saveSearchHistory: boolean;
  offlineMode: boolean;
}

interface SettingsModalProps {
  settings: ParkingSettingsState;
  lang: AppLang;
  hasGps: boolean;
  hasSearchAnchor: boolean;
  isFullscreen: boolean;
  isSignedIn: boolean;
  searchHistoryCount: number;
  cacheSizeLabel?: string;
  clockSynced?: boolean;
  testAudioActive?: boolean;
  onChange: (
    patch: Partial<ParkingSettingsState> & {
      clearResidentMiba?: boolean;
      clearAlarmToneUri?: boolean;
      clearTtsVoiceName?: boolean;
      clearBtCarDeviceName?: boolean;
    },
  ) => void;
  onImportAll: (prefs: StoredPreferences, options?: { replace?: boolean }) => void;
  onResetDefaults: () => void;
  onToggleFullscreen: () => void;
  onSetResidentMibaHere: () => void;
  onBackupToCloud: () => Promise<void>;
  onRestoreFromCloud: () => Promise<void>;
  onClearSearchHistory: () => void;
  onClearTempCache?: () => void;
  onRepeatQuickGuide?: () => void;
  onPickAudioFile?: (file: File) => void;
  onStopTestAlarm?: () => void;
  onTestAlarm: () => void;
  onNotify: (title: string, body: string, tone?: 'info' | 'warn' | 'danger' | 'ok') => void;
  onClose: () => void;
}

const RADIUS_PRESETS = [200, 400, 600, 1000, 1500, 2000];
const STAY_PRESETS = [1, 2, 3, 4, 6, 8, 12];
const LEAD_PRESETS = [10, 15, 20, 30, 45, 60];
const SECONDARY_LEAD_PRESETS = [5, 10, 15, 30];
const NIGHT_HOUR_PRESETS = [20, 21, 22];
const SNOOZE_PRESETS = [5, 10, 15];
const HOURS_24 = Array.from({ length: 24 }, (_, i) => i);
const AUTO_DIM_PRESETS = [0, 30, 60, 120];
const CACHE_MAX_PRESETS = [50, 100, 150, 250, 500];
const RAIN_MM_PRESETS = [2, 3, 5, 10];
const WIND_KMH_PRESETS = [35, 45, 60];
const BUDGET_ARS_PRESETS = [2000, 3000, 5000, 10000];

function normSearch(raw: string): string {
  return raw
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '');
}

export function SettingsModal({
  settings,
  lang,
  hasGps,
  hasSearchAnchor,
  isFullscreen,
  isSignedIn,
  searchHistoryCount,
  cacheSizeLabel = '~0.5 MB',
  clockSynced = false,
  testAudioActive = false,
  onChange,
  onImportAll,
  onResetDefaults,
  onToggleFullscreen,
  onSetResidentMibaHere,
  onBackupToCloud,
  onRestoreFromCloud,
  onClearSearchHistory,
  onClearTempCache,
  onRepeatQuickGuide,
  onPickAudioFile,
  onStopTestAlarm,
  onTestAlarm,
  onNotify,
  onClose,
}: SettingsModalProps) {
  type ParkingSettingsTab = 'vehicle' | 'alerts' | 'interface' | 'account' | 'about';
  const [activeTab, setActiveTab] = useState<ParkingSettingsTab>('vehicle');
  const [searchQuery, setSearchQuery] = useState('');
  const [cloudBusy, setCloudBusy] = useState(false);
  const [draggingChipIdx, setDraggingChipIdx] = useState<number | null>(null);
  const [dragOverChipIdx, setDragOverChipIdx] = useState<number | null>(null);
  const [ttsVoices, setTtsVoices] = useState<string[]>([]);
  const importInputRef = useRef<HTMLInputElement | null>(null);
  const audioFileInputRef = useRef<HTMLInputElement | null>(null);
  const drawerRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (typeof window === 'undefined' || !('speechSynthesis' in window)) return;
    const readVoices = () => {
      try {
        const names = (window.speechSynthesis.getVoices?.() ?? [])
          .map((v) => v.name)
          .filter((n): n is string => Boolean(n && n.trim()))
          .slice(0, 50);
        setTtsVoices(Array.from(new Set(names)));
      } catch {
        // ignore speech synthesis restrictions
      }
    };
    readVoices();
    window.speechSynthesis.addEventListener?.('voiceschanged', readVoices);
    return () => {
      window.speechSynthesis.removeEventListener?.('voiceschanged', readVoices);
    };
  }, []);

  const toggleChipVisible = (k: LayerChipKey) => {
    const exists = settings.visibleLayerChips.includes(k);
    const next = exists
      ? settings.visibleLayerChips.filter((x) => x !== k)
      : ALL_LAYER_CHIP_KEYS.filter((x) => x === k || settings.visibleLayerChips.includes(x));
    onChange({ visibleLayerChips: next });
  };

  const moveChip = (index: number, delta: number) => {
    const nextIndex = index + delta;
    if (nextIndex < 0 || nextIndex >= settings.layerChipOrder.length) return;
    const next = [...settings.layerChipOrder];
    const [moved] = next.splice(index, 1);
    next.splice(nextIndex, 0, moved);
    onChange({ layerChipOrder: next });
  };

  const handleExport = () => {
    const json = exportPreferencesJson(settings);
    const blob = new Blob([json], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'baquia-estacionar-config.json';
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    onNotify(t(lang, 'exportJsonBtn'), t(lang, 'jsonCopiedToast'), 'ok');
  };

  const handleImport = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    try {
      const envelope = parseImportedPreferencesEnvelope(await file.text());
      onImportAll(envelope.preferences, { replace: envelope.isFullParkingBackup });
      onNotify(t(lang, 'importJsonBtn'), t(lang, 'jsonImportedToast'), 'ok');
    } catch (err) {
      onNotify(
        t(lang, 'importJsonBtn'),
        err instanceof Error ? err.message : 'JSON error',
        'danger',
      );
    } finally {
      if (importInputRef.current) importInputRef.current.value = '';
    }
  };

  const handleCloudBackup = async () => {
    if (cloudBusy) return;
    setCloudBusy(true);
    try {
      await onBackupToCloud();
    } finally {
      setCloudBusy(false);
    }
  };

  const handleCloudRestore = async () => {
    if (cloudBusy) return;
    setCloudBusy(true);
    try {
      await onRestoreFromCloud();
    } finally {
      setCloudBusy(false);
    }
  };

  const copyContact = (title: string, number: string) => {
    if (navigator.clipboard?.writeText) {
      navigator.clipboard.writeText(number).catch(() => {});
    }
    onNotify(title, t(lang, 'copiedToast', { label: title, value: number }), 'ok');
  };

  const fmtRadius = (m: number) => {
    if (settings.unitSystem === 'imperial') {
      const miles = m / 1609.344;
      if (miles < 0.1) {
        return `${Math.round((m * 3.28084) / 10) * 10} ft`;
      }
      return `${miles.toFixed(1)} mi`;
    }
    return m >= 1000 ? `${(m / 1000).toFixed(m % 1000 === 0 ? 0 : 1)} km` : `${m} m`;
  };

  const fmtHour = (h: number) => `${String(h).padStart(2, '0')}:00`;

  const searchCatalog: Array<{
    id: string;
    tab: ParkingSettingsTab;
    sectionLabel: string;
    title: string;
    desc: string;
    keywords: string;
  }> = [
    {
      id: 'vehicle-nav',
      tab: 'vehicle',
      sectionLabel: t(lang, 'settingsTabVehicle'),
      title: `${t(lang, 'vehicleProfileTitle')} · ${t(lang, 'preferredNavAppTitle')}`,
      desc: `${t(lang, 'applyVehicleProfileTitle')}, Google Maps / Waze / Organic Maps / OsmAnd`,
      keywords: 'vehiculo vehicle auto moto utilitario carga navegador google maps waze organic osmand',
    },
    {
      id: 'ideal-budget-weather',
      tab: 'vehicle',
      sectionLabel: t(lang, 'settingsTabVehicle'),
      title: `${t(lang, 'idealParkingTitle')} · ${t(lang, 'blinkayBudgetTitle')}`,
      desc: `${t(lang, 'preferFreeTitle')}, ${t(lang, 'avoidNightCrimeTitle')}, ${t(lang, 'weatherThresholdsTitle')}`,
      keywords: 'gratis free medido blinkay presupuesto budget tope delito crime noche lluvia rain viento wind',
    },
    {
      id: 'miba-nearby-map',
      tab: 'vehicle',
      sectionLabel: t(lang, 'settingsTabVehicle'),
      title: `${t(lang, 'residentMibaTitle')} · ${t(lang, 'nearbyTitle')}`,
      desc: `${t(lang, 'coordFormatTitle')}, ${t(lang, 'mapOrientationTitle')}`,
      keywords: 'residente miba 300m radio cercano nearby coordenadas decimal dms brujula norte orientacion',
    },
    {
      id: 'alerts-profiles',
      tab: 'alerts',
      sectionLabel: t(lang, 'settingsTabAlerts'),
      title: `${t(lang, 'alertProfileTitle')} · ${t(lang, 'alarmToneTitle')}`,
      desc: `${t(lang, 'alarmVolumeTitle')}, ${t(lang, 'fadeInTitle')}, ${t(lang, 'vibrationPatternTitle')}`,
      keywords:
        'perfil profile suave medio intenso probar test tono tone audio cancion song volumen volume fade progresivo vibracion continua continuous sonido alarma pausar musica llamada call',
    },
    {
      id: 'alerts-reminders',
      tab: 'alerts',
      sectionLabel: t(lang, 'settingsTabAlerts'),
      title: `${t(lang, 'remAutoToggle')} · ${t(lang, 'nightQuietModeTitle')} · ${t(lang, 'snoozeDurationTitle')}`,
      desc: `${t(lang, 'escalatedRemindersTitle')}, ${t(lang, 'nightBeforeAlertTitle')}, ${t(lang, 'btCarReminderTitle')}`,
      keywords:
        'recordatorio reminder preaviso doble posponer snooze silencio nocturno quiet night noche feria fiab bluetooth foto nota calendario ics confirmar',
    },
    {
      id: 'alerts-tts',
      tab: 'alerts',
      sectionLabel: t(lang, 'settingsTabAlerts'),
      title: `${t(lang, 'ttsAlertsTitle')} · ${t(lang, 'ttsVoiceTitle')}`,
      desc: `${t(lang, 'ttsSpeechRateTitle')}, ${t(lang, 'ttsAudioDuckingTitle')}, ${t(lang, 'ttsAudioChannelTitle')}`,
      keywords: 'tts voz voice elegir selector velocidad speech rate ducking atenuar canal audio',
    },
    {
      id: 'ui-theme-lang',
      tab: 'interface',
      sectionLabel: t(lang, 'settingsTabInterface'),
      title: `${t(lang, 'languageTitle')} · ${t(lang, 'unitSystemTitle')} · ${t(lang, 'themeModeTitle')}`,
      desc: `${t(lang, 'amoledBlackTitle')}, ${t(lang, 'uiScaleTitle')}, ${t(lang, 'highContrastTitle')}`,
      keywords:
        'idioma language espanol english portugues unidades units metrico metric imperial km millas miles pies feet tema theme oscuro claro amoled daltonismo okabe contraste escala',
    },
    {
      id: 'ui-screen-chips',
      tab: 'interface',
      sectionLabel: t(lang, 'settingsTabInterface'),
      title: `${t(lang, 'keepScreenOnTitle')} · ${t(lang, 'autoDimTitle')}`,
      desc: `${t(lang, 'fullscreenTitle')}, ${t(lang, 'highlightSelectedTitle')}, chips (${settings.visibleLayerChips.length}/${ALL_LAYER_CHIP_KEYS.length})`,
      keywords: 'pantalla screen encendida oled dim atenuar completa fullscreen chips capas ochavas portones reservas orden',
    },
    {
      id: 'account-cloud',
      tab: 'account',
      sectionLabel: t(lang, 'settingsTabAccount'),
      title: `${t(lang, 'cloudBackupTitle')} · ${t(lang, 'offlineModeTitle')}`,
      desc: `${t(lang, 'wifiOnlyTitle')}, ${t(lang, 'searchHistorySettingTitle')}`,
      keywords: 'cuenta google nube cloud backup restaurar restore offline sin conexion wifi historial',
    },
    {
      id: 'account-cache-json',
      tab: 'account',
      sectionLabel: t(lang, 'settingsTabAccount'),
      title: `${t(lang, 'storageCacheTitle')} · ${t(lang, 'quickDiagnosticsTitle')}`,
      desc: t(lang, 'jsonBackupTitle'),
      keywords: 'cache almacenamiento storage limpiar diagnostico reloj json exportar importar reset restablecer',
    },
    {
      id: 'about-contacts-privacy',
      tab: 'about',
      sectionLabel: t(lang, 'settingsTabAbout'),
      title: `${t(lang, 'cabaUsefulTitle')} · ${t(lang, 'privacySectionTitle')}`,
      desc: t(lang, 'legalSectionTitle'),
      keywords: '147 911 107 103 grua acarreo whatsapp same policia defensa civil privacidad legal mapillary gcba',
    },
    {
      id: 'about-rate-ecosystem',
      tab: 'about',
      sectionLabel: t(lang, 'settingsTabAbout'),
      title: `${t(lang, 'rateUsTitle')} · ${t(lang, 'rateAndEcosystemTitle')}`,
      desc: t(lang, 'repeatGuideBtn'),
      keywords: 'valorar valoranos rate review baquia radar alarma estacionar ecosistema guia guide tutorial',
    },
  ];

  const normQuery = normSearch(searchQuery.trim());
  const filteredHits = !normQuery
    ? []
    : searchCatalog.filter((hit) => {
        const hay = normSearch(`${hit.title} ${hit.desc} ${hit.sectionLabel} ${hit.keywords}`);
        return normQuery
          .split(/\s+/)
          .filter(Boolean)
          .every((tok) => hay.includes(tok));
      });

  const jumpToTab = (tab: ParkingSettingsTab) => {
    setActiveTab(tab);
    setSearchQuery('');
    drawerRef.current?.scrollTo({ top: 0, behavior: 'smooth' });
  };

  const showVehicleMap = activeTab === 'vehicle';
  const showAlerts = activeTab === 'alerts';
  const showAppearance = activeTab === 'interface';
  const showCloudOffline = activeTab === 'account';
  const showContactsLegal = activeTab === 'about';

  return (
    <div
      className="settings-drawer-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label={t(lang, 'settingsTitle')}
      onClick={onClose}
    >
      <div
        ref={drawerRef}
        className="settings-drawer-panel"
        onClick={(e) => e.stopPropagation()}
      >
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Settings size={16} color="var(--accent)" />
            <div>
              <strong style={{ fontSize: 15 }}>{t(lang, 'settingsTitle')}</strong>
              <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                {t(lang, 'appSubtitleCaba')}
              </div>
            </div>
          </div>
          <button type="button" className="btn chip" onClick={onClose} aria-label={t(lang, 'close')}>
            <X size={14} />
          </button>
        </div>

        {/* Always-reachable quick tools strip matching Baquía Radar */}
        <div className="quick-tools-strip" aria-label={t(lang, 'quickToolsLabel')}>
          <button
            type="button"
            className={`quick-tool-btn ${settings.offlineMode ? 'active' : ''}`}
            onClick={() => onChange({ offlineMode: !settings.offlineMode })}
          >
            <WifiOff size={13} />
            {t(lang, 'offlineModeTitle').split(' ')[0]} {settings.offlineMode ? 'ON' : ''}
          </button>
          <button
            type="button"
            className={`quick-tool-btn ${isFullscreen ? 'active' : ''}`}
            onClick={onToggleFullscreen}
          >
            {isFullscreen ? <Minimize2 size={13} /> : <Maximize2 size={13} />}
            {isFullscreen ? t(lang, 'fullscreenExit') : t(lang, 'fullscreenEnter')}
          </button>
          <button
            type="button"
            className={`quick-tool-btn ${settings.nearbyEnabled ? 'active' : ''}`}
            onClick={() => onChange({ nearbyEnabled: !settings.nearbyEnabled })}
          >
            <Target size={13} />
            {fmtRadius(settings.nearbyRadiusMeters)}
          </button>
          <button
            type="button"
            className="quick-tool-btn"
            onClick={onTestAlarm}
          >
            <Volume2 size={13} />
            {t(lang, 'testAlarmBtn')}
          </button>
          <button
            type="button"
            className="quick-tool-btn"
            onClick={() => {
              if (onRepeatQuickGuide) {
                onRepeatQuickGuide();
              } else {
                onNotify(t(lang, 'quickGuideTitle'), t(lang, 'quickGuideBody'), 'info');
              }
            }}
          >
            <HelpCircle size={13} />
            {t(lang, 'repeatGuideBtn')}
          </button>
        </div>

        {/* Live search across all tabs with 1-tap jump */}
        <div style={{ position: 'relative' }}>
          <div style={{ position: 'relative', display: 'flex', alignItems: 'center' }}>
            <Search
              size={14}
              style={{
                position: 'absolute',
                left: 10,
                color: 'var(--muted)',
                pointerEvents: 'none',
              }}
            />
            <input
              type="search"
              className="input"
              style={{ width: '100%', paddingLeft: 30, paddingRight: searchQuery ? 28 : 10 }}
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder={t(lang, 'settingsSearchHint')}
              aria-label={t(lang, 'settingsSearchHint')}
            />
            {searchQuery && (
              <button
                type="button"
                className="btn chip"
                style={{ position: 'absolute', right: 4, padding: '2px 5px', border: 'none' }}
                onClick={() => setSearchQuery('')}
                aria-label={t(lang, 'close')}
              >
                <X size={13} />
              </button>
            )}
          </div>
          {normQuery && (
            <div className="settings-search-hits">
              {filteredHits.length === 0 ? (
                <div style={{ padding: '8px 6px', fontSize: 12, color: 'var(--muted)', textAlign: 'center' }}>
                  {t(lang, 'settingsSearchEmpty', { query: searchQuery.trim() })}
                </div>
              ) : (
                filteredHits.map((hit) => (
                  <button
                    key={hit.id}
                    type="button"
                    className="settings-search-hit-btn"
                    onClick={() => jumpToTab(hit.tab)}
                  >
                    <div style={{ minWidth: 0 }}>
                      <div style={{ fontSize: 12, fontWeight: 700 }}>{hit.title}</div>
                      <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                        {hit.sectionLabel} · {hit.desc}
                      </div>
                    </div>
                    <ChevronRight size={14} style={{ flexShrink: 0, color: 'var(--muted)' }} />
                  </button>
                ))
              )}
            </div>
          )}
        </div>

        {/* 5-tab navigation bar matching Baquía Radar Web */}
        <div className="settings-tabs settings-tabs-5" role="tablist" aria-label={t(lang, 'settingsTitle')}>
          {(
            [
              ['vehicle', t(lang, 'settingsTabVehicle')],
              ['alerts', t(lang, 'settingsTabAlerts')],
              ['interface', t(lang, 'settingsTabInterface')],
              ['account', t(lang, 'settingsTabAccount')],
              ['about', t(lang, 'settingsTabAbout')],
            ] as Array<[ParkingSettingsTab, string]>
          ).map(([tabId, label]) => (
            <button
              key={tabId}
              type="button"
              role="tab"
              aria-selected={activeTab === tabId}
              className={`settings-tab-btn ${activeTab === tabId ? 'active' : ''}`}
              onClick={() => setActiveTab(tabId)}
            >
              {label}
            </button>
          ))}
        </div>

        {/* 1. APPEARANCE, LANGUAGE & INTERFACE */}
        {showAppearance && (
          <div className="settings-section">
            <strong style={{ fontSize: 13, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
              <Palette size={14} color="var(--accent)" /> {t(lang, 'settingsCatAppearance')}
            </strong>

            <div>
              <span className="field-label">{t(lang, 'languageTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['system', t(lang, 'langSystem')],
                    ['es', t(lang, 'langEs')],
                    ['en', t(lang, 'langEn')],
                    ['pt', t(lang, 'langPt')],
                  ] as Array<[AppLanguagePreference, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.language === val ? 'primary' : ''}`}
                    onClick={() => onChange({ language: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <div>
              <span className="field-label">{t(lang, 'unitSystemTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['metric', t(lang, 'unitMetric')],
                    ['imperial', t(lang, 'unitImperial')],
                  ] as Array<[UnitSystem, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.unitSystem === val ? 'primary' : ''}`}
                    onClick={() => onChange({ unitSystem: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <div>
              <span className="field-label">{t(lang, 'themeModeTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['system', t(lang, 'themeSystem')],
                    ['light', t(lang, 'themeLight')],
                    ['dark', t(lang, 'themeDark')],
                  ] as Array<[ThemeModePref, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.themeMode === val ? 'primary' : ''}`}
                    onClick={() => onChange({ themeMode: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'amoledBlackTitle')}</strong>
                <small>{t(lang, 'amoledBlackSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.amoledBlack}
                onChange={(e) => onChange({ amoledBlack: e.target.checked })}
              />
            </label>

            <div>
              <span className="field-label">{t(lang, 'uiScaleTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['normal', t(lang, 'uiScaleNormal')],
                    ['large', t(lang, 'uiScaleLarge')],
                    ['xlarge', t(lang, 'uiScaleXlarge')],
                  ] as Array<[UiScale, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.uiScale === val ? 'primary' : ''}`}
                    onClick={() => onChange({ uiScale: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'highContrastTitle')}</strong>
                <small>{t(lang, 'highContrastSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.highContrast}
                onChange={(e) => onChange({ highContrast: e.target.checked })}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'colorblindTitle')}</strong>
                <small>{t(lang, 'colorblindSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.colorblindFriendly}
                onChange={(e) => onChange({ colorblindFriendly: e.target.checked })}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'highlightSelectedTitle')}</strong>
                <small>{t(lang, 'highlightSelectedSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.highlightSelectedElement}
                onChange={(e) => onChange({ highlightSelectedElement: e.target.checked })}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'reducedMotionTitle')}</strong>
                <small>{t(lang, 'reducedMotionSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.reducedMotion}
                onChange={(e) => onChange({ reducedMotion: e.target.checked })}
              />
            </label>

            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
              <span style={{ fontSize: 12 }}>
                <strong>{t(lang, 'fullscreenTitle')}</strong>
                <div style={{ fontSize: 11, color: 'var(--muted)' }}>{t(lang, 'fullscreenSub')}</div>
              </span>
              <button
                type="button"
                className={`btn chip ${isFullscreen ? 'primary' : ''}`}
                onClick={() => {
                  onToggleFullscreen();
                  onClose();
                }}
              >
                {isFullscreen ? <Minimize2 size={12} /> : <Maximize2 size={12} />}
                {isFullscreen ? t(lang, 'fullscreenExit') : t(lang, 'activate')}
              </button>
            </div>

            <div>
              <span className="field-label">{t(lang, 'keepScreenOnTitle')}</span>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 4 }}>
                {t(lang, 'keepScreenOnSub')}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['never', t(lang, 'keepScreenNever')],
                    ['activeSession', t(lang, 'keepScreenActive')],
                    ['charging', t(lang, 'keepScreenCharging')],
                    ['always', t(lang, 'keepScreenAlways')],
                  ] as Array<[KeepScreenOnMode, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.keepScreenOnMode === val ? 'primary' : ''}`}
                    onClick={() => onChange({ keepScreenOnMode: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <div>
              <span className="field-label">{t(lang, 'autoDimTitle')}</span>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 4 }}>
                {t(lang, 'autoDimSub')}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {AUTO_DIM_PRESETS.map((sec) => (
                  <button
                    key={sec}
                    type="button"
                    className={`btn chip ${settings.autoDimSeconds === sec ? 'primary' : ''}`}
                    onClick={() => onChange({ autoDimSeconds: sec })}
                  >
                    {sec === 0 ? t(lang, 'autoDimOff') : t(lang, 'autoDimSec', { sec })}
                  </button>
                ))}
              </div>
            </div>

            <div>
              <span className="field-label">{t(lang, 'preferredNavAppTitle')}</span>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 4 }}>
                {t(lang, 'preferredNavAppSub')}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['ask', t(lang, 'navAppAsk')],
                    ['google_maps', t(lang, 'navAppGoogle')],
                    ['waze', t(lang, 'navAppWaze')],
                    ['organic_maps', t(lang, 'navAppOrganic')],
                    ['osmand', t(lang, 'navAppOsmand')],
                  ] as Array<[PreferredNavApp, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.preferredNavApp === val ? 'primary' : ''}`}
                    onClick={() => onChange({ preferredNavApp: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <div>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 4 }}>
                <span className="field-label" style={{ marginBottom: 0 }}>
                  {t(lang, 'chipsOrderTitle', { visible: settings.visibleLayerChips.length, total: ALL_LAYER_CHIP_KEYS.length })}
                </span>
                <button
                  type="button"
                  className="btn chip"
                  onClick={() => onChange({ layerChipOrder: [...ALL_LAYER_CHIP_KEYS] })}
                >
                  <RotateCcw size={11} /> {t(lang, 'chipsResetOrder')}
                </button>
              </div>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 6 }}>
                {t(lang, 'chipsOrderSub')}
              </div>
              <div
                style={{
                  border: '1px solid var(--border)',
                  borderRadius: 12,
                  maxHeight: 260,
                  overflowY: 'auto',
                }}
              >
                {settings.layerChipOrder.map((chip, idx) => {
                  const visible = settings.visibleLayerChips.includes(chip);
                  const isDragging = draggingChipIdx === idx;
                  const isDropTarget = dragOverChipIdx === idx && draggingChipIdx !== null && draggingChipIdx !== idx;
                  return (
                    <div
                      key={chip}
                      draggable
                      onDragStart={(e) => {
                        setDraggingChipIdx(idx);
                        e.dataTransfer.effectAllowed = 'move';
                        try {
                          e.dataTransfer.setData('text/plain', String(idx));
                        } catch {
                          // ignore in restricted environments
                        }
                      }}
                      onDragOver={(e) => {
                        e.preventDefault();
                        e.dataTransfer.dropEffect = 'move';
                        if (dragOverChipIdx !== idx) setDragOverChipIdx(idx);
                      }}
                      onDragLeave={() => {
                        if (dragOverChipIdx === idx) setDragOverChipIdx(null);
                      }}
                      onDrop={(e) => {
                        e.preventDefault();
                        const fromIdx = draggingChipIdx;
                        setDraggingChipIdx(null);
                        setDragOverChipIdx(null);
                        if (fromIdx === null || fromIdx === idx) return;
                        const next = [...settings.layerChipOrder];
                        const [moved] = next.splice(fromIdx, 1);
                        next.splice(idx, 0, moved);
                        onChange({ layerChipOrder: next });
                      }}
                      onDragEnd={() => {
                        setDraggingChipIdx(null);
                        setDragOverChipIdx(null);
                      }}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 8,
                        padding: '6px 10px',
                        borderTop: idx > 0 ? '1px solid var(--border)' : 'none',
                        boxShadow: isDropTarget ? 'inset 0 2px 0 var(--accent)' : 'none',
                        background: isDragging ? 'rgba(14,165,233,0.12)' : 'transparent',
                        opacity: isDragging ? 0.65 : 1,
                        cursor: 'grab',
                        fontSize: 12,
                        userSelect: 'none',
                      }}
                    >
                      <label style={{ display: 'inline-flex', alignItems: 'center', gap: 6, cursor: 'pointer', flex: 1 }}>
                        <input
                          type="checkbox"
                          checked={visible}
                          onChange={() => toggleChipVisible(chip)}
                        />
                        <LayerSwatch chip={chip} colorblindFriendly={settings.colorblindFriendly} />
                        <span style={{ fontWeight: visible ? 600 : 400 }}>
                          {localizeLayerChipLabel(chip, lang)}
                        </span>
                      </label>
                      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 3 }}>
                        <button
                          type="button"
                          className="btn chip"
                          disabled={idx === 0}
                          aria-label={t(lang, 'chipsMoveUp')}
                          title={t(lang, 'chipsMoveUp')}
                          onClick={() => moveChip(idx, -1)}
                          style={{ padding: '2px 4px' }}
                        >
                          <ArrowUp size={11} />
                        </button>
                        <button
                          type="button"
                          className="btn chip"
                          disabled={idx === settings.layerChipOrder.length - 1}
                          aria-label={t(lang, 'chipsMoveDown')}
                          title={t(lang, 'chipsMoveDown')}
                          onClick={() => moveChip(idx, 1)}
                          style={{ padding: '2px 4px' }}
                        >
                          <ArrowDown size={11} />
                        </button>
                        <span
                          title={t(lang, 'dragHandleTooltip')}
                          aria-label={t(lang, 'dragHandleTooltip')}
                          style={{
                            display: 'inline-flex',
                            alignItems: 'center',
                            padding: '2px 4px',
                            color: 'var(--muted)',
                            cursor: 'grab',
                          }}
                        >
                          <GripHorizontal size={15} />
                        </span>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          </div>
        )}

        {/* 2. REMINDERS & ALARMS */}
        {showAlerts && (
          <div className="settings-section">
            <strong style={{ fontSize: 13, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
              <Bell size={14} color="#f59e0b" /> {t(lang, 'settingsCatAlerts')}
            </strong>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'remAutoToggle')}</strong>
                <small>{t(lang, 'remAutoSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.remEnabled}
                onChange={(e) => onChange({ remEnabled: e.target.checked })}
              />
            </label>

            <div>
              <span className="field-label">{t(lang, 'stayDefaultLabel', { hours: settings.stayHours })}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4 }}>
                {STAY_PRESETS.map((h) => (
                  <button
                    key={h}
                    type="button"
                    className={`btn chip ${settings.stayHours === h ? 'primary' : ''}`}
                    onClick={() => onChange({ stayHours: h })}
                  >
                    {h} h
                  </button>
                ))}
              </div>
            </div>

            <div>
              <span className="field-label">{t(lang, 'leadDefaultLabel', { mins: settings.remLeadMin })}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4 }}>
                {LEAD_PRESETS.map((m) => (
                  <button
                    key={m}
                    type="button"
                    className={`btn chip ${settings.remLeadMin === m ? 'primary' : ''}`}
                    onClick={() => onChange({ remLeadMin: m })}
                  >
                    {m} min
                  </button>
                ))}
              </div>
            </div>

            <div>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6, flexWrap: 'wrap', marginBottom: 4 }}>
                <span className="field-label" style={{ marginBottom: 0 }}>
                  {t(lang, 'alertProfileTitle')}
                </span>
                {isAlertProfileCustomized(settings.alertProfiles, settings.alertProfile) && (
                  <span
                    className="badge"
                    style={{
                      fontSize: '0.68rem',
                      padding: '2px 7px',
                      borderRadius: 999,
                      background: 'rgba(14, 165, 233, 0.14)',
                      color: 'var(--primary)',
                      fontWeight: 700,
                    }}
                  >
                    {t(lang, 'alertProfileCustomizedBadge')}
                  </span>
                )}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['soft', t(lang, 'alertProfileSoft')],
                    ['medium', t(lang, 'alertProfileMedium')],
                    ['intense', t(lang, 'alertProfileIntense')],
                  ] as Array<[AlertProfile, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.alertProfile === val ? 'primary' : ''}`}
                    onClick={() => onChange(applyAlertProfile(settings, val))}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
                <button
                  type="button"
                  id="save-alert-profile-btn"
                  className="btn primary"
                  style={{ fontSize: '0.76rem', padding: '5px 10px' }}
                  onClick={() => {
                    const savedPatch = saveAlertProfileConfig(settings);
                    onChange(savedPatch);
                    const profileLabel =
                      settings.alertProfile === 'soft'
                        ? t(lang, 'alertProfileSoft')
                        : settings.alertProfile === 'intense'
                          ? t(lang, 'alertProfileIntense')
                          : t(lang, 'alertProfileMedium');
                    onNotify(
                      t(lang, 'alertProfileTitle'),
                      t(lang, 'alertProfileSavedToast', { profile: profileLabel }),
                      'ok',
                    );
                  }}
                >
                  <Save size={13} /> {t(lang, 'saveAlertProfileBtn')}
                </button>
                <button
                  type="button"
                  id="reset-alert-profile-btn"
                  className="btn"
                  style={{ fontSize: '0.76rem', padding: '5px 10px' }}
                  onClick={() => {
                    onChange(resetAlertProfiles(settings, false));
                    const profileLabel =
                      settings.alertProfile === 'soft'
                        ? t(lang, 'alertProfileSoft')
                        : settings.alertProfile === 'intense'
                          ? t(lang, 'alertProfileIntense')
                          : t(lang, 'alertProfileMedium');
                    onNotify(
                      t(lang, 'alertProfileTitle'),
                      t(lang, 'alertProfileResetToast', { profile: profileLabel }),
                      'info',
                    );
                  }}
                >
                  <RotateCcw size={13} /> {t(lang, 'resetAlertProfileBtn')}
                </button>
                <button
                  type="button"
                  id="reset-all-alert-profiles-btn"
                  className="btn"
                  style={{ fontSize: '0.76rem', padding: '5px 10px' }}
                  onClick={() => {
                    onChange(resetAlertProfiles(settings, true));
                    onNotify(
                      t(lang, 'alertProfileTitle'),
                      t(lang, 'alertProfilesAllResetToast'),
                      'info',
                    );
                  }}
                >
                  {t(lang, 'resetAllAlertProfilesBtn')}
                </button>
              </div>
              <small style={{ display: 'block', marginTop: 6, color: 'var(--text-muted)', fontSize: '0.72rem' }}>
                {t(lang, 'alertProfileHelperHint')}
              </small>
            </div>

            <div style={{ padding: 10, borderRadius: 10, border: '1px solid var(--border)', display: 'flex', flexDirection: 'column', gap: 8 }}>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6, flexWrap: 'wrap' }}>
                <span className="field-label" style={{ marginBottom: 0, display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                  <Music size={13} /> {t(lang, 'alarmToneTitle')}
                </span>
                <span style={{ fontSize: 11, color: 'var(--muted)' }}>
                  {settings.alarmToneLabel
                    ? settings.alarmToneLabel
                    : t(lang, 'alarmToneSystemDefault', {
                        preset:
                          settings.alarmTone === 'chime'
                            ? t(lang, 'alarmToneChime')
                            : settings.alarmTone === 'bell'
                              ? t(lang, 'alarmToneBell')
                              : settings.alarmTone === 'urgent'
                                ? t(lang, 'alarmToneUrgent')
                                : t(lang, 'alarmToneDefault'),
                      })}
                </span>
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['default', t(lang, 'alarmToneDefault')],
                    ['chime', t(lang, 'alarmToneChime')],
                    ['bell', t(lang, 'alarmToneBell')],
                    ['urgent', t(lang, 'alarmToneUrgent')],
                  ] as Array<[AlarmTone, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    disabled={settings.vibrationOnly}
                    className={`btn chip ${!settings.alarmToneLabel && settings.alarmTone === val ? 'primary' : ''}`}
                    onClick={() => onChange(saveAlertProfileConfig(settings, { alarmTone: val }))}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center' }}>
                <input
                  ref={audioFileInputRef}
                  type="file"
                  accept="audio/*"
                  style={{ display: 'none' }}
                  onChange={(e) => {
                    const f = e.target.files?.[0];
                    if (f && onPickAudioFile) {
                      onPickAudioFile(f);
                    }
                    if (audioFileInputRef.current) audioFileInputRef.current.value = '';
                  }}
                />
                {onPickAudioFile && (
                  <button
                    type="button"
                    disabled={settings.vibrationOnly}
                    className="btn chip"
                    onClick={() => audioFileInputRef.current?.click()}
                  >
                    <Music size={12} /> {t(lang, 'songAudioBtn')}
                  </button>
                )}
                {(settings.alarmToneUri || settings.alarmToneLabel) && (
                  <button
                    type="button"
                    className="btn chip"
                    onClick={() => {
                      onChange({ clearAlarmToneUri: true });
                      onNotify(t(lang, 'alarmToneTitle'), t(lang, 'alarmToneResetToast'), 'info');
                    }}
                  >
                    <RotateCcw size={12} /> {t(lang, 'toneResetDefaultBtn')}
                  </button>
                )}
              </div>
              {settings.alarmToneLabel && (
                <small style={{ fontSize: 11, color: 'var(--muted)' }}>
                  {t(lang, 'webCustomAudioNote', { label: settings.alarmToneLabel })}
                </small>
              )}
            </div>

            {!settings.vibrationOnly && (
              <>
                <div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 4 }}>
                    <span className="field-label" style={{ marginBottom: 0 }}>{t(lang, 'alarmVolumeTitle')}</span>
                    <strong style={{ fontSize: 12 }}>{Math.round(settings.alarmVolume * 100)}%</strong>
                  </div>
                  <input
                    type="range"
                    aria-label={t(lang, 'alarmVolumeTitle')}
                    min={0.1}
                    max={1}
                    step={0.05}
                    value={settings.alarmVolume}
                    style={{ width: '100%' }}
                    onChange={(e) =>
                      onChange(
                        saveAlertProfileConfig(settings, {
                          alarmVolume: Number(Number(e.target.value).toFixed(2)),
                        }),
                      )
                    }
                  />
                </div>

                <div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 4 }}>
                    <span className="field-label" style={{ marginBottom: 0 }}>{t(lang, 'fadeInTitle')}</span>
                    <strong style={{ fontSize: 12 }}>
                      {settings.fadeInSeconds === 0
                        ? '0 s'
                        : t(lang, 'fadeInValue', { sec: settings.fadeInSeconds })}
                    </strong>
                  </div>
                  <input
                    type="range"
                    aria-label={t(lang, 'fadeInTitle')}
                    min={0}
                    max={60}
                    step={5}
                    value={settings.fadeInSeconds}
                    style={{ width: '100%' }}
                    onChange={(e) =>
                      onChange(
                        saveAlertProfileConfig(settings, {
                          fadeInSeconds: Number(e.target.value),
                        }),
                      )
                    }
                  />
                </div>
              </>
            )}

            <div>
              <span className="field-label">{t(lang, 'vibrationPatternTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['off', t(lang, 'vibOff')],
                    ['gentle', t(lang, 'vibGentle')],
                    ['rapidPulses', t(lang, 'vibRapid')],
                    ['continuous', t(lang, 'vibContinuous')],
                    ['intense', t(lang, 'vibIntense')],
                  ] as Array<[VibrationPattern, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.vibrationPattern === val ? 'primary' : ''}`}
                    onClick={() => onChange(saveAlertProfileConfig(settings, { vibrationPattern: val }))}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'vibrationOnlyTitle')}</strong>
                <small>{t(lang, 'vibrationOnlySub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.vibrationOnly}
                onChange={(e) => onChange(saveAlertProfileConfig(settings, { vibrationOnly: e.target.checked }))}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'soundAlertsTitle')}</strong>
                <small>{t(lang, 'soundAlertsSub')}</small>
              </span>
              <input
                type="checkbox"
                disabled={settings.vibrationOnly}
                checked={settings.soundAlerts}
                onChange={(e) => onChange(saveAlertProfileConfig(settings, { soundAlerts: e.target.checked }))}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'hapticAlertsTitle')}</strong>
                <small>{t(lang, 'hapticAlertsSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.hapticAlerts}
                onChange={(e) => onChange(saveAlertProfileConfig(settings, { hapticAlerts: e.target.checked }))}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'pauseMusicTitle')}</strong>
                <small>{t(lang, 'pauseMusicSub')}</small>
              </span>
              <input
                type="checkbox"
                disabled={settings.vibrationOnly}
                checked={settings.pauseMusicOnAlarm}
                onChange={(e) => onChange({ pauseMusicOnAlarm: e.target.checked })}
              />
            </label>

            <div>
              <span className="field-label">{t(lang, 'duringCallTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['vibrateOnly', t(lang, 'duringCallVibrateOnly')],
                    ['softInEar', t(lang, 'duringCallSoftInEar')],
                    ['normal', t(lang, 'duringCallNormal')],
                  ] as Array<[DuringCallBehavior, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.duringCallBehavior === val ? 'primary' : ''}`}
                    onClick={() => onChange({ duringCallBehavior: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'ttsAlertsTitle')}</strong>
                <small>{t(lang, 'ttsAlertsSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.ttsAlerts}
                onChange={(e) => onChange(saveAlertProfileConfig(settings, { ttsAlerts: e.target.checked }))}
              />
            </label>

            {settings.ttsAlerts && (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 8, paddingLeft: 8, borderLeft: '2px solid var(--border)' }}>
                <div>
                  <span className="field-label">{t(lang, 'ttsSpeechRateTitle')}</span>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                    {(
                      [
                        [0.85, t(lang, 'ttsSpeechRateSlow')],
                        [1.0, t(lang, 'ttsSpeechRateNormal')],
                        [1.25, t(lang, 'ttsSpeechRateFast')],
                      ] as Array<[number, string]>
                    ).map(([rate, lbl]) => (
                      <button
                        key={rate}
                        type="button"
                        className={`btn chip ${Math.abs(settings.ttsSpeechRate - rate) < 0.05 ? 'primary' : ''}`}
                        onClick={() => onChange({ ttsSpeechRate: rate })}
                      >
                        {lbl}
                      </button>
                    ))}
                  </div>
                </div>

                <div>
                  <span className="field-label">{t(lang, 'ttsVoiceTitle')}</span>
                  <select
                    aria-label={t(lang, 'ttsVoiceTitle')}
                    className="input"
                    style={{ width: '100%' }}
                    value={settings.ttsVoiceName ?? ''}
                    onChange={(e) => {
                      const val = e.target.value.trim();
                      if (!val) {
                        onChange({ clearTtsVoiceName: true });
                      } else {
                        onChange({ ttsVoiceName: val });
                      }
                    }}
                  >
                    <option value="">{t(lang, 'ttsVoiceSystemDefault')}</option>
                    {settings.ttsVoiceName && !ttsVoices.includes(settings.ttsVoiceName) && (
                      <option value={settings.ttsVoiceName}>{settings.ttsVoiceName}</option>
                    )}
                    {ttsVoices.map((voiceName) => (
                      <option key={voiceName} value={voiceName}>
                        {voiceName}
                      </option>
                    ))}
                  </select>
                </div>

                <label className="switch-row">
                  <span>
                    <strong>{t(lang, 'ttsAudioDuckingTitle')}</strong>
                    <small>{t(lang, 'ttsAudioDuckingSub')}</small>
                  </span>
                  <input
                    type="checkbox"
                    checked={settings.ttsAudioDucking}
                    onChange={(e) => onChange({ ttsAudioDucking: e.target.checked })}
                  />
                </label>

                <div>
                  <span className="field-label">{t(lang, 'ttsAudioChannelTitle')}</span>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                    {(
                      [
                        ['navigation', t(lang, 'ttsChannelNav')],
                        ['media', t(lang, 'ttsChannelMedia')],
                        ['alarm', t(lang, 'ttsChannelAlarm')],
                      ] as Array<[TtsAudioChannel, string]>
                    ).map(([ch, lbl]) => (
                      <button
                        key={ch}
                        type="button"
                        className={`btn chip ${settings.ttsAudioChannel === ch ? 'primary' : ''}`}
                        onClick={() => onChange({ ttsAudioChannel: ch })}
                      >
                        {lbl}
                      </button>
                    ))}
                  </div>
                </div>
              </div>
            )}

            <div>
              <span className="field-label">{t(lang, 'snoozeDurationTitle')}</span>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 4 }}>
                {t(lang, 'snoozeDurationSub')}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {SNOOZE_PRESETS.map((mins) => (
                  <button
                    key={mins}
                    type="button"
                    className={`btn chip ${settings.snoozeMinutes === mins ? 'primary' : ''}`}
                    onClick={() => onChange({ snoozeMinutes: mins })}
                  >
                    {mins} min
                  </button>
                ))}
              </div>
            </div>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'nightQuietModeTitle')}</strong>
                <small>{t(lang, 'nightQuietModeSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.nightQuietModeEnabled}
                onChange={(e) => onChange({ nightQuietModeEnabled: e.target.checked })}
              />
            </label>

            {settings.nightQuietModeEnabled && (
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                <div>
                  <span className="field-label">{t(lang, 'nightQuietFromLabel')}</span>
                  <select
                    aria-label={t(lang, 'nightQuietFromLabel')}
                    className="input"
                    style={{ width: '100%' }}
                    value={settings.nightQuietStartHour}
                    onChange={(e) => onChange({ nightQuietStartHour: Number(e.target.value) })}
                  >
                    {HOURS_24.map((h) => (
                      <option key={h} value={h}>
                        {fmtHour(h)}
                      </option>
                    ))}
                  </select>
                </div>
                <div>
                  <span className="field-label">{t(lang, 'nightQuietToLabel')}</span>
                  <select
                    aria-label={t(lang, 'nightQuietToLabel')}
                    className="input"
                    style={{ width: '100%' }}
                    value={settings.nightQuietEndHour}
                    onChange={(e) => onChange({ nightQuietEndHour: Number(e.target.value) })}
                  >
                    {HOURS_24.map((h) => (
                      <option key={h} value={h}>
                        {fmtHour(h)}
                      </option>
                    ))}
                  </select>
                </div>
              </div>
            )}

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'escalatedRemindersTitle')}</strong>
                <small>{t(lang, 'escalatedRemindersSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.escalatedReminders}
                onChange={(e) => onChange({ escalatedReminders: e.target.checked })}
              />
            </label>

            {settings.escalatedReminders && (
              <div>
                <span className="field-label">{t(lang, 'secondaryLeadTitle')}</span>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                  {SECONDARY_LEAD_PRESETS.map((m) => (
                    <button
                      key={m}
                      type="button"
                      className={`btn chip ${settings.secondaryLeadMin === m ? 'primary' : ''}`}
                      onClick={() => onChange({ secondaryLeadMin: m })}
                    >
                      {m} min
                    </button>
                  ))}
                </div>
              </div>
            )}

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'nightBeforeAlertTitle')}</strong>
                <small>{t(lang, 'nightBeforeAlertSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.nightBeforeAlertEnabled}
                onChange={(e) => onChange({ nightBeforeAlertEnabled: e.target.checked })}
              />
            </label>

            {settings.nightBeforeAlertEnabled && (
              <div>
                <span className="field-label">{t(lang, 'nightBeforeHourLabel')}</span>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                  {NIGHT_HOUR_PRESETS.map((h) => (
                    <button
                      key={h}
                      type="button"
                      className={`btn chip ${settings.nightBeforeAlertHour === h ? 'primary' : ''}`}
                      onClick={() => onChange({ nightBeforeAlertHour: h })}
                    >
                      {h}:00 h
                    </button>
                  ))}
                </div>
              </div>
            )}

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'btCarReminderTitle')}</strong>
                <small>{t(lang, 'btCarReminderSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.btCarDisconnectReminder}
                onChange={(e) => onChange({ btCarDisconnectReminder: e.target.checked })}
              />
            </label>

            {settings.btCarDisconnectReminder && (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                <label htmlFor="bt-car-device-input" className="field-label">{t(lang, 'btCarDeviceLabel')}</label>
                <input
                  id="bt-car-device-input"
                  aria-label={t(lang, 'btCarDeviceLabel')}
                  type="text"
                  className="input"
                  maxLength={80}
                  value={settings.btCarDeviceName ?? ''}
                  placeholder={t(lang, 'btCarDeviceHint')}
                  onChange={(e) => onChange({ btCarDeviceName: e.target.value })}
                />
                <span style={{ fontSize: 11, color: 'var(--muted)' }}>{t(lang, 'btAndroidOnlyHint')}</span>
              </div>
            )}

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'promptNotePhotoTitle')}</strong>
                <small>{t(lang, 'promptNotePhotoSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.promptParkingNotePhoto}
                onChange={(e) => onChange({ promptParkingNotePhoto: e.target.checked })}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'autoCalendarIcsTitle')}</strong>
                <small>{t(lang, 'autoCalendarIcsSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.autoOfferCalendarIcs}
                onChange={(e) => onChange({ autoOfferCalendarIcs: e.target.checked })}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'confirmFinishTitle')}</strong>
                <small>{t(lang, 'confirmFinishSettingSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.confirmFinishSession}
                onChange={(e) => onChange({ confirmFinishSession: e.target.checked })}
              />
            </label>

            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
              <button type="button" className="btn primary" onClick={onTestAlarm}>
                <Volume2 size={14} /> {t(lang, 'testAlarmBtn')}
              </button>
              {testAudioActive && onStopTestAlarm && (
                <button type="button" className="btn" onClick={onStopTestAlarm}>
                  <Square size={13} /> {t(lang, 'stopTestAlarmBtn')}
                </button>
              )}
            </div>
          </div>
        )}

        {/* 3. VEHICLE, RESIDENT MIBA 300M & MAP */}
        {showVehicleMap && (
          <div className="settings-section">
            <strong style={{ fontSize: 13, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
              <Car size={14} color="#0ea5e9" /> {t(lang, 'settingsCatVehicleMap')}
            </strong>

            <div>
              <span className="field-label">{t(lang, 'vehicleProfileTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['car', t(lang, 'vehicleCar')],
                    ['moto', t(lang, 'vehicleMoto')],
                    ['utility', t(lang, 'vehicleUtility')],
                  ] as Array<[VehicleProfile, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.vehicleProfile === val ? 'primary' : ''}`}
                    onClick={() => onChange({ vehicleProfile: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'applyVehicleProfileTitle')}</strong>
                <small>{t(lang, 'applyVehicleProfileSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.applyVehicleProfileToMap}
                onChange={(e) => onChange({ applyVehicleProfileToMap: e.target.checked })}
              />
            </label>

            <div style={{ padding: 10, borderRadius: 10, border: '1px solid var(--border)', display: 'flex', flexDirection: 'column', gap: 8 }}>
              <strong style={{ fontSize: 12 }}>{t(lang, 'idealParkingTitle')}</strong>
              <label className="switch-row">
                <span>
                  <strong>{t(lang, 'preferFreeTitle')}</strong>
                  <small>{t(lang, 'preferFreeSub')}</small>
                </span>
                <input
                  type="checkbox"
                  checked={settings.preferFreeOverMetered}
                  onChange={(e) => onChange({ preferFreeOverMetered: e.target.checked })}
                />
              </label>

              <label className="switch-row">
                <span>
                  <strong>{t(lang, 'avoidNightCrimeTitle')}</strong>
                  <small>{t(lang, 'avoidNightCrimeSub')}</small>
                </span>
                <input
                  type="checkbox"
                  checked={settings.avoidNightCrimeZones}
                  onChange={(e) => onChange({ avoidNightCrimeZones: e.target.checked })}
                />
              </label>

              <label className="switch-row">
                <span>
                  <strong>{t(lang, 'blinkayBudgetTitle')}</strong>
                  <small>{t(lang, 'blinkayBudgetSub')}</small>
                </span>
                <input
                  type="checkbox"
                  checked={settings.blinkayBudgetAlertEnabled}
                  onChange={(e) => onChange({ blinkayBudgetAlertEnabled: e.target.checked })}
                />
              </label>

              {settings.blinkayBudgetAlertEnabled && (
                <div>
                  <span className="field-label">{t(lang, 'blinkayBudgetMaxLabel')}</span>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                    {BUDGET_ARS_PRESETS.map((ars) => (
                      <button
                        key={ars}
                        type="button"
                        className={`btn chip ${settings.blinkayMaxBudgetArs === ars ? 'primary' : ''}`}
                        onClick={() => onChange({ blinkayMaxBudgetArs: ars })}
                      >
                        ${ars.toLocaleString('es-AR')}
                      </button>
                    ))}
                  </div>
                </div>
              )}

              <strong style={{ fontSize: 12, marginTop: 2 }}>{t(lang, 'weatherThresholdsTitle')}</strong>
              <label className="switch-row">
                <span>
                  <strong>{t(lang, 'weatherRainAlertTitle')}</strong>
                </span>
                <input
                  type="checkbox"
                  checked={settings.weatherRainAlertEnabled}
                  onChange={(e) => onChange({ weatherRainAlertEnabled: e.target.checked })}
                />
              </label>
              {settings.weatherRainAlertEnabled && (
                <div>
                  <span className="field-label">{t(lang, 'weatherRainMinLabel')}</span>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                    {RAIN_MM_PRESETS.map((mm) => (
                      <button
                        key={mm}
                        type="button"
                        className={`btn chip ${settings.weatherRainMinMm === mm ? 'primary' : ''}`}
                        onClick={() => onChange({ weatherRainMinMm: mm })}
                      >
                        {mm} mm
                      </button>
                    ))}
                  </div>
                </div>
              )}

              <label className="switch-row">
                <span>
                  <strong>{t(lang, 'weatherWindAlertTitle')}</strong>
                </span>
                <input
                  type="checkbox"
                  checked={settings.weatherWindAlertEnabled}
                  onChange={(e) => onChange({ weatherWindAlertEnabled: e.target.checked })}
                />
              </label>
              {settings.weatherWindAlertEnabled && (
                <div>
                  <span className="field-label">{t(lang, 'weatherWindMinLabel')}</span>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                    {WIND_KMH_PRESETS.map((kmh) => (
                      <button
                        key={kmh}
                        type="button"
                        className={`btn chip ${settings.weatherWindMinKmh === kmh ? 'primary' : ''}`}
                        onClick={() => onChange({ weatherWindMinKmh: kmh })}
                      >
                        {kmh} km/h
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </div>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'residentMibaTitle')}</strong>
                <small>{t(lang, 'residentMibaSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.residentMibaEnabled}
                onChange={(e) => onChange({ residentMibaEnabled: e.target.checked })}
              />
            </label>

            {settings.residentMibaEnabled && (
              <div
                style={{
                  padding: 10,
                  borderRadius: 10,
                  border: '1px solid rgba(16, 185, 129, 0.45)',
                  background: 'rgba(16, 185, 129, 0.1)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 6,
                }}
              >
                <div style={{ fontSize: 12, fontWeight: 600 }}>
                  {settings.residentMibaLat !== undefined && settings.residentMibaLng !== undefined
                    ? t(lang, 'residentMibaSaved', {
                        label:
                          settings.residentMibaLabel ||
                          formatCoordinates(
                            settings.residentMibaLat,
                            settings.residentMibaLng,
                            settings.coordinateFormat,
                          ),
                      })
                    : t(lang, 'residentMibaUnset')}
                </div>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                  <button type="button" className="btn chip primary" onClick={onSetResidentMibaHere}>
                    <Home size={12} /> {t(lang, 'residentMibaSetCurrent')}
                  </button>
                  {settings.residentMibaLat !== undefined && (
                    <button
                      type="button"
                      className="btn chip danger"
                      onClick={() => onChange({ clearResidentMiba: true, residentMibaEnabled: false })}
                    >
                      <Trash2 size={12} /> {t(lang, 'residentMibaClear')}
                    </button>
                  )}
                </div>
              </div>
            )}

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'nearbyTitle')}</strong>
                <small>{t(lang, 'nearbyToggle', { radius: fmtRadius(settings.nearbyRadiusMeters) })}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.nearbyEnabled}
                onChange={(e) => onChange({ nearbyEnabled: e.target.checked })}
              />
            </label>

            {settings.nearbyEnabled && (
              <>
                <div>
                  <input
                    id="parking-radius-slider"
                    type="range"
                    min={100}
                    max={3000}
                    step={50}
                    style={{ width: '100%', accentColor: 'var(--accent)' }}
                    value={settings.nearbyRadiusMeters}
                    onChange={(e) => onChange({ nearbyRadiusMeters: Number(e.target.value) })}
                  />
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4, marginTop: 4 }}>
                    {RADIUS_PRESETS.map((m) => (
                      <button
                        key={m}
                        type="button"
                        className={`btn chip ${settings.nearbyRadiusMeters === m ? 'primary' : ''}`}
                        onClick={() => onChange({ nearbyRadiusMeters: m })}
                      >
                        {fmtRadius(m)}
                      </button>
                    ))}
                  </div>
                </div>

                <div>
                  <span className="field-label">{t(lang, 'nearbyAnchorLabel')}</span>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                    {(
                      [
                        ['auto', t(lang, 'anchorAuto')],
                        ['gps', hasGps ? t(lang, 'anchorGps') : t(lang, 'anchorGps')],
                        ['search', hasSearchAnchor ? t(lang, 'anchorSearch') : t(lang, 'anchorSearch')],
                        ['center', t(lang, 'anchorCenter')],
                      ] as Array<[NearbyAnchorMode, string]>
                    ).map(([val, lbl]) => (
                      <button
                        key={val}
                        type="button"
                        className={`btn chip ${settings.nearbyAnchor === val ? 'primary' : ''}`}
                        onClick={() => onChange({ nearbyAnchor: val })}
                      >
                        {lbl}
                      </button>
                    ))}
                  </div>
                </div>
              </>
            )}

            <div>
              <span className="field-label">{t(lang, 'coordFormatTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['decimal', t(lang, 'coordDecimal')],
                    ['dms', t(lang, 'coordDms')],
                  ] as Array<[CoordinateFormat, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.coordinateFormat === val ? 'primary' : ''}`}
                    onClick={() => onChange({ coordinateFormat: val })}
                  >
                    {lbl}
                  </button>
                ))}
              </div>
            </div>

            <div>
              <span className="field-label">{t(lang, 'mapOrientationTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                {(
                  [
                    ['northUp', t(lang, 'mapOrientationNorth')],
                    ['headingUp', t(lang, 'mapOrientationHeading')],
                  ] as Array<[MapOrientation, string]>
                ).map(([val, lbl]) => (
                  <button
                    key={val}
                    type="button"
                    className={`btn chip ${settings.mapOrientation === val ? 'primary' : ''}`}
                    onClick={() => onChange({ mapOrientation: val })}
                  >
                    <Compass size={12} /> {lbl}
                  </button>
                ))}
              </div>
            </div>
          </div>
        )}

        {/* 4. CLOUD BACKUP, SEARCH HISTORY, CACHE & OFFLINE */}
        {showCloudOffline && (
          <div className="settings-section">
            <strong style={{ fontSize: 13, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
              <CloudUpload size={14} color="#10b981" /> {t(lang, 'settingsCatCloudOffline')}
            </strong>

            <div>
              <strong style={{ fontSize: 12 }}>{t(lang, 'cloudBackupTitle')}</strong>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 6 }}>
                {isSignedIn ? t(lang, 'cloudBackupSub') : t(lang, 'accountAnonDesc')}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                <button
                  type="button"
                  className="btn chip primary"
                  disabled={!isSignedIn || settings.offlineMode || cloudBusy}
                  onClick={() => void handleCloudBackup()}
                >
                  <CloudUpload size={12} /> {t(lang, 'cloudBackupSaveBtn')}
                </button>
                <button
                  type="button"
                  className="btn chip"
                  disabled={!isSignedIn || settings.offlineMode || cloudBusy}
                  onClick={() => void handleCloudRestore()}
                >
                  <CloudDownload size={12} /> {t(lang, 'cloudBackupRestoreBtn')}
                </button>
              </div>
            </div>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'searchHistorySettingTitle')}</strong>
                <small>{t(lang, 'searchHistorySettingSub', { count: searchHistoryCount })}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.saveSearchHistory}
                onChange={(e) => onChange({ saveSearchHistory: e.target.checked })}
              />
            </label>

            {searchHistoryCount > 0 && (
              <div>
                <button type="button" className="btn chip" onClick={onClearSearchHistory}>
                  <Trash2 size={12} /> {t(lang, 'searchClearHistory')}
                </button>
              </div>
            )}

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'offlineModeTitle')}</strong>
                <small>{t(lang, 'offlineModeSub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.offlineMode}
                onChange={(e) => onChange({ offlineMode: e.target.checked })}
              />
            </label>

            <label className="switch-row">
              <span>
                <strong>{t(lang, 'wifiOnlyTitle')}</strong>
                <small>{t(lang, 'wifiOnlySub')}</small>
              </span>
              <input
                type="checkbox"
                checked={settings.wifiOnlyHeavyDownloads}
                onChange={(e) => onChange({ wifiOnlyHeavyDownloads: e.target.checked })}
              />
            </label>

            <div style={{ padding: 10, borderRadius: 10, border: '1px solid var(--border)', display: 'flex', flexDirection: 'column', gap: 6 }}>
              <strong style={{ fontSize: 12 }}>{t(lang, 'storageCacheTitle')}</strong>
              <span style={{ fontSize: 11, color: 'var(--muted)' }}>
                {t(lang, 'storageCacheSub', { size: cacheSizeLabel, max: settings.cacheMaxMb })}
              </span>
              <div>
                <span className="field-label">{t(lang, 'cacheMaxTitle')}</span>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                  {CACHE_MAX_PRESETS.map((mb) => (
                    <button
                      key={mb}
                      type="button"
                      className={`btn chip ${settings.cacheMaxMb === mb ? 'primary' : ''}`}
                      onClick={() => onChange({ cacheMaxMb: mb })}
                    >
                      {mb} MB
                    </button>
                  ))}
                </div>
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                <button
                  type="button"
                  className="btn chip"
                  onClick={() => {
                    onClearTempCache?.();
                    onNotify(t(lang, 'storageCacheTitle'), t(lang, 'cacheClearedMsg'), 'ok');
                  }}
                >
                  <Trash2 size={12} /> {t(lang, 'clearCacheBtn')}
                </button>
              </div>
              <div style={{ fontSize: 11, color: 'var(--muted)', borderTop: '1px solid var(--border)', paddingTop: 6 }}>
                <strong style={{ color: 'var(--fg)', display: 'block', marginBottom: 2 }}>
                  {t(lang, 'quickDiagnosticsTitle')}
                </strong>
                {hasGps ? t(lang, 'diagGpsReady') : t(lang, 'diagGpsIdle')} ·{' '}
                {clockSynced ? t(lang, 'diagClockSynced') : t(lang, 'diagClockDevice')} ·{' '}
                {t(lang, 'diagLayersCount')}
              </div>
            </div>

            <div>
              <span className="field-label">{t(lang, 'jsonBackupTitle')}</span>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                <button type="button" className="btn chip" onClick={handleExport}>
                  <Download size={12} /> {t(lang, 'exportJsonBtn')}
                </button>
                <button
                  type="button"
                  className="btn chip"
                  onClick={() => importInputRef.current?.click()}
                >
                  <Upload size={12} /> {t(lang, 'importJsonBtn')}
                </button>
                <button
                  type="button"
                  className="btn chip danger"
                  onClick={() => {
                    if (window.confirm(t(lang, 'resetConfirmBody'))) {
                      onResetDefaults();
                    }
                  }}
                >
                  <RotateCcw size={12} /> {t(lang, 'resetDefaultsBtn')}
                </button>
                <input
                  ref={importInputRef}
                  type="file"
                  accept="application/json,.json"
                  style={{ display: 'none' }}
                  onChange={handleImport}
                />
              </div>
            </div>
          </div>
        )}

        {/* 5. OFFLINE CABA USEFUL NUMBERS, ECOSYSTEM, PRIVACY & LEGAL */}
        {showContactsLegal && (
          <div className="settings-section">
            <strong style={{ fontSize: 13, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
              <Phone size={14} color="#16a34a" /> {t(lang, 'settingsCatEmergencyLegal')}
            </strong>

            <div>
              <strong style={{ fontSize: 12.5 }}>{t(lang, 'cabaUsefulTitle')}</strong>
              <div style={{ fontSize: 11, color: 'var(--muted)', marginBottom: 8 }}>
                {t(lang, 'cabaUsefulSub')}
              </div>
              <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                {CABA_USEFUL_CONTACTS.map((c) => (
                  <div
                    key={c.id}
                    style={{
                      padding: 8,
                      borderRadius: 10,
                      border: '1px solid var(--border)',
                      display: 'flex',
                      flexDirection: 'column',
                      gap: 4,
                    }}
                  >
                    <strong style={{ fontSize: 12 }}>{t(lang, c.titleKey)}</strong>
                    <span style={{ fontSize: 11, color: 'var(--muted)' }}>{t(lang, c.subtitleKey)}</span>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, marginTop: 2 }}>
                      <a
                        href={c.href}
                        target={c.isWhatsApp ? '_blank' : undefined}
                        rel={c.isWhatsApp ? 'noopener noreferrer' : undefined}
                        className="btn chip primary"
                      >
                        {c.isWhatsApp ? <ExternalLink size={11} /> : <Phone size={11} />}
                        {c.isWhatsApp ? t(lang, 'whatsappAction') : t(lang, 'callAction')}
                      </a>
                      <button
                        type="button"
                        className="btn chip"
                        onClick={() => copyContact(t(lang, c.titleKey), c.number)}
                      >
                        <Copy size={11} /> {t(lang, 'copyNumberAction')} ({c.number})
                      </button>
                    </div>
                  </div>
                ))}
              </div>
            </div>

            <div style={{ padding: 10, borderRadius: 10, border: '1px solid var(--border)', display: 'flex', flexDirection: 'column', gap: 6 }}>
              <strong style={{ fontSize: 12 }}>{t(lang, 'rateAndEcosystemTitle')}</strong>
              <div style={{ fontSize: 12, fontWeight: 700 }}>{t(lang, 'rateUsTitle')}</div>
              <div style={{ fontSize: 11, color: 'var(--muted)' }}>{t(lang, 'rateUsSub')}</div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                <a
                  href="https://play.google.com/store/apps/details?id=ar.com.hqsolutions.estacionar"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="btn chip primary"
                >
                  ★ {t(lang, 'rateUsBtn')} <ExternalLink size={10} />
                </a>
                {onRepeatQuickGuide && (
                  <button
                    type="button"
                    className="btn chip"
                    onClick={() => {
                      onClose();
                      onRepeatQuickGuide();
                    }}
                  >
                    {t(lang, 'repeatGuideBtn')}
                  </button>
                )}
              </div>
              <div style={{ fontSize: 11, fontWeight: 700, marginTop: 4 }}>{t(lang, 'ecosystemAppsTitle')}</div>
              <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 6, fontSize: 11 }}>
                  <span>
                    <strong>Baquía Estacionar</strong> <span className="badge ok">{t(lang, 'ecosystemCurrentBadge')}</span>
                    <div style={{ color: 'var(--muted)' }}>{t(lang, 'ecosystemParkingDesc')}</div>
                  </span>
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 6, fontSize: 11 }}>
                  <span>
                    <strong>Baquía Radar</strong>
                    <div style={{ color: 'var(--muted)' }}>{t(lang, 'ecosystemRadarDesc')}</div>
                  </span>
                  <a
                    href="https://gps-radar-lhoazz2k7q-ue.a.run.app"
                    target="_blank"
                    rel="noopener noreferrer"
                    className="btn chip"
                  >
                    {t(lang, 'ecosystemOpenBtn')} <ExternalLink size={10} />
                  </a>
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 6, fontSize: 11 }}>
                  <span>
                    <strong>Baquía Alarma (GPS_Alarm)</strong>
                    <div style={{ color: 'var(--muted)' }}>{t(lang, 'ecosystemAlarmDesc')}</div>
                  </span>
                  <a
                    href="https://play.google.com/store/apps/details?id=ar.com.hqsolutions.alarma"
                    target="_blank"
                    rel="noopener noreferrer"
                    className="btn chip"
                  >
                    {t(lang, 'ecosystemOpenBtn')} <ExternalLink size={10} />
                  </a>
                </div>
              </div>
            </div>

            <div style={{ marginTop: 6, padding: 8, borderRadius: 10, border: '1px solid var(--border)' }}>
              <strong style={{ fontSize: 12, display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                <ShieldCheck size={13} color="var(--accent)" /> {t(lang, 'privacySectionTitle')}
              </strong>
              <div style={{ fontSize: 11, color: 'var(--muted)', whiteSpace: 'pre-line', marginTop: 4 }}>
                {t(lang, 'privacyBullets')}
              </div>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 6 }}>
                <a
                  href="/privacy"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="btn chip"
                  style={{ display: 'inline-flex' }}
                >
                  {t(lang, 'privacyPolicyBtn')} <ExternalLink size={10} />
                </a>
                <a
                  href="/terms"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="btn chip"
                  style={{ display: 'inline-flex' }}
                >
                  {t(lang, 'termsBtn')} <ExternalLink size={10} />
                </a>
              </div>
            </div>

            <div style={{ fontSize: 11, color: 'var(--muted)', whiteSpace: 'pre-line', lineHeight: 1.45 }}>
              <strong style={{ color: 'var(--fg)', display: 'block', marginBottom: 4 }}>
                {t(lang, 'legalSectionTitle')}
              </strong>
              {t(lang, 'legalBullets')}
            </div>
          </div>
        )}
      </div>
    </div>
  );
}

export default SettingsModal;
