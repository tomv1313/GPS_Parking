/**
 * Local preference persistence (theme, stay duration, reminder lead minutes, nearby radius filter,
 * accessibility, visible layer chips, offline mode, and last CABA map viewport).
 */
import { ALL_LAYER_CHIP_KEYS, type LayerChipKey } from '../types/parking.ts';

export interface MapViewport {
  lng: number;
  lat: number;
  zoom: number;
}

export type UiScale = 'normal' | 'large' | 'xlarge';
export type NearbyAnchorMode = 'auto' | 'gps' | 'search' | 'center';

export interface StoredPreferences {
  darkMode?: boolean;
  stayHours?: number;
  remEnabled?: boolean;
  remLeadMin?: number;
  mapView?: MapViewport;
  // Nearby distance filter (adapted from Baquía Radar)
  nearbyEnabled?: boolean;
  nearbyRadiusMeters?: number;
  nearbyAnchor?: NearbyAnchorMode;
  // Layer chip customization
  visibleLayerChips?: LayerChipKey[];
  layerChipsVersion?: number;
  // Accessibility & alerts (adapted from Baquía Radar)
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
const CURRENT_CHIPS_VERSION = 3;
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
const VALID_CHIP_SET = new Set<LayerChipKey>(ALL_LAYER_CHIP_KEYS);
const VALID_SCALES = new Set<UiScale>(['normal', 'large', 'xlarge']);
const VALID_ANCHORS = new Set<NearbyAnchorMode>(['auto', 'gps', 'search', 'center']);

export const DEFAULT_CABA_VIEW: MapViewport = {
  lng: -58.4027,
  lat: -34.5917,
  zoom: 15,
};

function clampViewport(v: unknown): MapViewport | undefined {
  if (!v || typeof v !== 'object') return undefined;
  const obj = v as Record<string, unknown>;
  const lng = Number(obj.lng);
  const lat = Number(obj.lat);
  const zoom = Number(obj.zoom);
  if (!Number.isFinite(lng) || !Number.isFinite(lat) || !Number.isFinite(zoom)) return undefined;
  if (lat < -34.72 || lat > -34.51 || lng < -58.55 || lng > -58.32) return undefined;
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
  if (typeof p.stayHours === 'number' && Number.isFinite(p.stayHours) && p.stayHours >= 1 && p.stayHours <= 24) {
    out.stayHours = Math.round(p.stayHours);
  }
  if (typeof p.remEnabled === 'boolean') out.remEnabled = p.remEnabled;
  if (typeof p.remLeadMin === 'number' && Number.isFinite(p.remLeadMin) && p.remLeadMin >= 5 && p.remLeadMin <= 720) {
    out.remLeadMin = Math.round(p.remLeadMin);
  }
  const mv = clampViewport(p.mapView);
  if (mv) out.mapView = mv;

  if (typeof p.nearbyEnabled === 'boolean') out.nearbyEnabled = p.nearbyEnabled;
  if (typeof p.nearbyRadiusMeters === 'number' && Number.isFinite(p.nearbyRadiusMeters)) {
    out.nearbyRadiusMeters = Math.max(100, Math.min(3000, Math.round(p.nearbyRadiusMeters / 50) * 50));
  }
  if (typeof p.nearbyAnchor === 'string' && VALID_ANCHORS.has(p.nearbyAnchor as NearbyAnchorMode)) {
    out.nearbyAnchor = p.nearbyAnchor as NearbyAnchorMode;
  }

  const savedVer = typeof p.layerChipsVersion === 'number' ? p.layerChipsVersion : 1;
  if (Array.isArray(p.visibleLayerChips)) {
    const seen = new Set<LayerChipKey>();
    const chips: LayerChipKey[] = [];
    for (const item of p.visibleLayerChips) {
      if (typeof item === 'string' && VALID_CHIP_SET.has(item as LayerChipKey) && !seen.has(item as LayerChipKey)) {
        seen.add(item as LayerChipKey);
        chips.push(item as LayerChipKey);
      }
    }
    if (savedVer < 2) {
      for (const added of V2_NEW_CHIPS) {
        if (!seen.has(added)) {
          seen.add(added);
          chips.push(added);
        }
      }
    }
    if (savedVer < 3) {
      for (const added of V3_NEW_CHIPS) {
        if (!seen.has(added)) {
          seen.add(added);
          chips.push(added);
        }
      }
    }
    out.visibleLayerChips = ALL_LAYER_CHIP_KEYS.filter((k) => seen.has(k));
    out.layerChipsVersion = CURRENT_CHIPS_VERSION;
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

export function savePreferencesPatch(patch: Partial<StoredPreferences>): void {
  try {
    const current = loadPreferences();
    const withVer =
      patch.visibleLayerChips !== undefined
        ? { ...patch, layerChipsVersion: CURRENT_CHIPS_VERSION }
        : patch;
    const merged: StoredPreferences = sanitizePreferences({ ...current, ...withVer });
    window.localStorage.setItem(PREFS_KEY, JSON.stringify(merged));
  } catch {
    // ignore storage quota or private mode failures
  }
}

export function exportPreferencesJson(prefs: StoredPreferences): string {
  return JSON.stringify(
    {
      app: 'baquia-estacionar',
      version: 1,
      exportedAt: new Date().toISOString(),
      preferences: sanitizePreferences(prefs),
    },
    null,
    2,
  );
}

export function parseImportedPreferencesJson(text: string): StoredPreferences {
  const parsed = JSON.parse(text) as Record<string, unknown>;
  if (!parsed || typeof parsed !== 'object') {
    throw new Error('Archivo de configuración inválido.');
  }
  const source =
    parsed.preferences && typeof parsed.preferences === 'object' ? parsed.preferences : parsed;
  const sanitized = sanitizePreferences(source);
  if (Object.keys(sanitized).length === 0) {
    throw new Error('El archivo no contiene preferencias válidas de Baquía Estacionar.');
  }
  return sanitized;
}
