/**
 * Local preference persistence (theme, stay duration, reminder lead minutes, last CABA map viewport).
 */

export interface MapViewport {
  lng: number;
  lat: number;
  zoom: number;
}

export interface StoredPreferences {
  darkMode?: boolean;
  stayHours?: number;
  remEnabled?: boolean;
  remLeadMin?: number;
  mapView?: MapViewport;
}

const PREFS_KEY = 'baquia_prefs_v1';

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

export function loadPreferences(): StoredPreferences {
  try {
    const raw = window.localStorage.getItem(PREFS_KEY);
    if (!raw) return {};
    const p = JSON.parse(raw) as Record<string, unknown>;
    const out: StoredPreferences = {};
    if (typeof p.darkMode === 'boolean') out.darkMode = p.darkMode;
    if (typeof p.stayHours === 'number' && p.stayHours >= 1 && p.stayHours <= 24) {
      out.stayHours = Math.round(p.stayHours);
    }
    if (typeof p.remEnabled === 'boolean') out.remEnabled = p.remEnabled;
    if (typeof p.remLeadMin === 'number' && p.remLeadMin >= 5 && p.remLeadMin <= 720) {
      out.remLeadMin = Math.round(p.remLeadMin);
    }
    const mv = clampViewport(p.mapView);
    if (mv) out.mapView = mv;
    return out;
  } catch {
    return {};
  }
}

export function savePreferencesPatch(patch: Partial<StoredPreferences>): void {
  try {
    const current = loadPreferences();
    const merged: StoredPreferences = { ...current, ...patch };
    if (patch.mapView) {
      const clamped = clampViewport(patch.mapView);
      if (clamped) merged.mapView = clamped;
    }
    window.localStorage.setItem(PREFS_KEY, JSON.stringify(merged));
  } catch {
    // ignore storage quota or private mode failures
  }
}
