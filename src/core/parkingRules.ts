import { holidayNameForIsoDate } from '@baquia/kit/core/holidays';
import type { HolidayItem, LayerVisibility, RuleCode, SelectedFeature } from '../types/parking';

export const BA_TZ = 'America/Argentina/Buenos_Aires';
// Argentina has been fixed at UTC-3 year-round (no DST) since 2009.
const ART_OFFSET_MS = -3 * 60 * 60 * 1000;

export type RegimeType = 'ave' | 'med' | 'caj' | 'centro' | 'school' | 'banco' | 'embajada';

export interface ArtParts {
  year: number;
  month: number; // 1..12
  day: number; // 1..31
  dow: number; // 0=Sun..6=Sat
  hour: number;
  minute: number;
  minuteOfDay: number;
  isoDate: string; // YYYY-MM-DD
}

export function toArtParts(epochMs: number): ArtParts {
  // Shift epoch by UTC-3 and read UTC fields deterministically regardless of host/browser TZ
  const shifted = new Date(epochMs + ART_OFFSET_MS);
  const year = shifted.getUTCFullYear();
  const month = shifted.getUTCMonth() + 1;
  const day = shifted.getUTCDate();
  const dow = shifted.getUTCDay();
  const hour = shifted.getUTCHours();
  const minute = shifted.getUTCMinutes();
  const isoDate = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
  return { year, month, day, dow, hour, minute, minuteOfDay: hour * 60 + minute, isoDate };
}

export function artDateTimeToEpochMs(isoDate: string, timeHHMM: string): number {
  const dateMatch = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(String(isoDate || '').trim());
  const timeMatch = /^(\d{1,2}):(\d{1,2})$/.exec(String(timeHHMM || '').trim());
  if (!dateMatch || !timeMatch) return 0;
  const y = Number(dateMatch[1]);
  const m = Number(dateMatch[2]);
  const d = Number(dateMatch[3]);
  const hh = Number(timeMatch[1]);
  const mm = Number(timeMatch[2]);
  if (
    !Number.isInteger(y) ||
    m < 1 ||
    m > 12 ||
    d < 1 ||
    d > 31 ||
    hh < 0 ||
    hh > 23 ||
    mm < 0 ||
    mm > 59
  ) {
    return 0;
  }
  const check = new Date(Date.UTC(y, m - 1, d, 12, 0, 0));
  if (
    check.getUTCFullYear() !== y ||
    check.getUTCMonth() + 1 !== m ||
    check.getUTCDate() !== d
  ) {
    return 0;
  }
  // UTC time = ART time + 3 hours
  return Date.UTC(y, m - 1, d, hh + 3, mm, 0, 0);
}

const DOW_SHORT_BY_LANG = {
  es: ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'],
  en: ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
  pt: ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'],
} as const;

export function fmtArtDayTag(epochMs: number, lang: 'es' | 'en' | 'pt' = 'es'): string {
  const p = toArtParts(epochMs);
  const dows = DOW_SHORT_BY_LANG[lang] || DOW_SHORT_BY_LANG.es;
  return `${dows[p.dow]} ${p.day}/${String(p.month).padStart(2, '0')}`;
}

const TODAY_LABEL_BY_LANG = { es: 'Hoy', en: 'Today', pt: 'Hoje' } as const;
const TOMORROW_LABEL_BY_LANG = { es: 'Mañana', en: 'Tomorrow', pt: 'Amanhã' } as const;

export function fmtArtShort(
  epochMs: number,
  referenceMs?: number,
  lang: 'es' | 'en' | 'pt' = 'es',
): string {
  const p = toArtParts(epochMs);
  const dows = DOW_SHORT_BY_LANG[lang] || DOW_SHORT_BY_LANG.es;
  const hm = `${String(p.hour).padStart(2, '0')}:${String(p.minute).padStart(2, '0')}`;
  const dayTag = `${dows[p.dow]} ${p.day}`;
  if (referenceMs !== undefined) {
    const ref = toArtParts(referenceMs);
    if (p.isoDate === ref.isoDate) {
      const today = TODAY_LABEL_BY_LANG[lang] || TODAY_LABEL_BY_LANG.es;
      return `${today} ${dayTag} ${hm}`;
    }
    const tomorrow = toArtParts(referenceMs + 86_400_000);
    if (p.isoDate === tomorrow.isoDate) {
      const tmr = TOMORROW_LABEL_BY_LANG[lang] || TOMORROW_LABEL_BY_LANG.es;
      return `${tmr} ${dayTag} ${hm}`;
    }
  }
  return `${dayTag}/${String(p.month).padStart(2, '0')} ${hm}`;
}

export function fmtArtHM(epochMs: number): string {
  const p = toArtParts(epochMs);
  return `${String(p.hour).padStart(2, '0')}:${String(p.minute).padStart(2, '0')}`;
}

export function fmtDuration(mins: number): string {
  const rounded = Math.max(0, Math.round(mins));
  const h = Math.floor(rounded / 60);
  const m = rounded % 60;
  if (h === 0) return `${m} min`;
  if (m === 0) return `${h} h`;
  return `${h} h ${m} min`;
}

export function buildHolidayMap(items: HolidayItem[]): Map<string, string> {
  const map = new Map<string, string>();
  for (const h of items) {
    if (h.fecha) map.set(h.fecha, h.nombre || 'Feriado Nacional');
  }
  return map;
}

export function resolveHolidayName(
  isoDate: string,
  holidays: Map<string, string>,
): string | null {
  const fromMap = holidays.get(isoDate);
  if (fromMap) return fromMap;
  const year = Number(isoDate.slice(0, 4));
  if (Number.isFinite(year) && year >= 2028) {
    return holidayNameForIsoDate(isoDate);
  }
  return null;
}

function getDayKindFromParts(
  p: ArtParts,
  holidays: Map<string, string>,
): 'weekday' | 'saturday' | 'holiday' {
  if (p.dow === 0 || resolveHolidayName(p.isoDate, holidays) !== null) return 'holiday';
  if (p.dow === 6) return 'saturday';
  return 'weekday';
}

export function getDayKindAt(epochMs: number, holidays: Map<string, string>): 'weekday' | 'saturday' | 'holiday' {
  return getDayKindFromParts(toArtParts(epochMs), holidays);
}

export function isRegimeActiveAt(
  regime: RegimeType,
  epochMs: number,
  holidays: Map<string, string>,
): boolean {
  const p = toArtParts(epochMs);
  const kind = getDayKindFromParts(p, holidays);
  if (regime === 'ave') {
    return kind === 'weekday' && p.minuteOfDay >= 7 * 60 && p.minuteOfDay < 21 * 60;
  }
  if (regime === 'centro') {
    // Ley 5.786 Área Ambiental Buenos Aires Centro: días hábiles 11:00–16:00
    return kind === 'weekday' && p.minuteOfDay >= 11 * 60 && p.minuteOfDay < 16 * 60;
  }
  if (regime === 'school') {
    // Art. 7.1.9 inc. l.2 + Sube y Baja: horario escolar hábil típico 07:00–19:00
    return kind === 'weekday' && p.minuteOfDay >= 7 * 60 && p.minuteOfDay < 19 * 60;
  }
  if (regime === 'banco') {
    // Art. 7.1.9 inc. l.5: horario bancario CABA días hábiles 10:00–15:00
    return kind === 'weekday' && p.minuteOfDay >= 10 * 60 && p.minuteOfDay < 15 * 60;
  }
  if (regime === 'embajada') {
    // Cap. 7.2 Art. 7.2.2 b / 7.2.3: horario habitual de atención 09:00–17:00
    return kind === 'weekday' && p.minuteOfDay >= 9 * 60 && p.minuteOfDay < 17 * 60;
  }
  // med (Blinkay) and caj (Cajones Azules): Lun-Vie hábiles 8-20, Sábados 8-13, Dom/Feriados gratis/libre
  if (kind === 'weekday') return p.minuteOfDay >= 8 * 60 && p.minuteOfDay < 20 * 60;
  if (kind === 'saturday') return p.minuteOfDay >= 8 * 60 && p.minuteOfDay < 13 * 60;
  return false;
}

export interface FeriaWindowResult {
  nowActive: boolean;
  crossesIntoActive: boolean;
  firstOnMs: number | null;
  firstOffMs: number | null;
}

/** Evaluate whether a weekly FIAB street fair (single weekday dow 0..6, h0..h1 minutes) is active now or starts during the planned stay. */
export function evalFeriaWindow(
  dow: number,
  h0Min: number,
  h1Min: number,
  startMs: number,
  stayHours: number,
): FeriaWindowResult {
  if (dow < 0 || dow > 6 || h1Min <= h0Min || !Number.isFinite(startMs) || !Number.isFinite(stayHours)) {
    return { nowActive: false, crossesIntoActive: false, firstOnMs: null, firstOffMs: null };
  }
  const endMs = startMs + Math.max(0, Math.round(stayHours * 60)) * 60_000;
  const startParts = toArtParts(startMs);
  const nowActive = startParts.dow === dow && startParts.minuteOfDay >= h0Min && startParts.minuteOfDay < h1Min;
  const startArtDayMidnightMs =
    Date.UTC(startParts.year, startParts.month - 1, startParts.day, 3, 0, 0, 0);
  const maxDays = Math.min(31, Math.ceil(Math.max(0, endMs - startMs) / 86_400_000) + 2);
  let firstOnMs: number | null = null;
  let firstOffMs: number | null = null;

  for (let dayOffset = 0; dayOffset < maxDays; dayOffset++) {
    const dayMidnightMs = startArtDayMidnightMs + dayOffset * 86_400_000;
    const dayDow = (startParts.dow + dayOffset) % 7;
    if (dayDow !== dow) continue;
    const winStartMs = dayMidnightMs + h0Min * 60_000;
    const winEndMs = dayMidnightMs + h1Min * 60_000;
    if (nowActive && dayOffset === 0) {
      if (winEndMs < endMs) {
        firstOffMs = winEndMs;
      }
    } else if (winStartMs > startMs && winStartMs < endMs) {
      if (firstOnMs === null) firstOnMs = winStartMs;
      if (winEndMs < endMs && firstOffMs === null) firstOffMs = winEndMs;
      break;
    }
  }

  return {
    nowActive,
    crossesIntoActive: !nowActive && firstOnMs !== null,
    firstOnMs,
    firstOffMs,
  };
}

/** Compute which FIAB weekdays (0..6) are currently active vs. starting during the stay window (for MapLibre dynamic styling). */
export function computeFeriaDowStates(
  startMs: number,
  stayHours: number,
): { activeNowDows: number[]; crossingDows: number[] } {
  const activeNowDows: number[] = [];
  const crossingDows: number[] = [];
  for (let d = 0; d <= 6; d++) {
    // Representative FIAB core hours (8:00–14:00 covers 87% of fairs; map uses broad 08:00–20:00 indicator and exact inspector checks h0..h1)
    const w = evalFeriaWindow(d, 8 * 60, 14 * 60, startMs, stayHours);
    if (w.nowActive) activeNowDows.push(d);
    else if (w.crossesIntoActive) crossingDows.push(d);
  }
  return { activeNowDows, crossingDows };
}

const FERIA_WEEKLY_DAY_LABELS_BY_LANG = {
  es: [
    'Todos los domingos',
    'Todos los lunes',
    'Todos los martes',
    'Todos los miércoles',
    'Todos los jueves',
    'Todos los viernes',
    'Todos los sábados',
  ],
  en: [
    'Every Sunday',
    'Every Monday',
    'Every Tuesday',
    'Every Wednesday',
    'Every Thursday',
    'Every Friday',
    'Every Saturday',
  ],
  pt: [
    'Todos os domingos',
    'Todas as segundas',
    'Todas as terças',
    'Todas as quartas',
    'Todas as quintas',
    'Todas as sextas',
    'Todos os sábados',
  ],
} as const;

function fmtMinsHM(mins: number): string {
  const hh = String(Math.floor(mins / 60)).padStart(2, '0');
  const mm = String(mins % 60).padStart(2, '0');
  return `${hh}:${mm}`;
}

/**
 * Formats a FIAB street fair weekday. Only adds "Todos los <día>" / "Every <day>"
 * when the fair has a fixed constant weekly day (dow 0..6); otherwise returns
 * the raw label untouched.
 */
export function formatFeriaWeeklyDay(
  dow?: number | null,
  fallbackDia?: string,
  lang: 'es' | 'en' | 'pt' = 'es',
): string {
  if (typeof dow === 'number' && Number.isInteger(dow) && dow >= 0 && dow <= 6) {
    const labels = FERIA_WEEKLY_DAY_LABELS_BY_LANG[lang] || FERIA_WEEKLY_DAY_LABELS_BY_LANG.es;
    return labels[dow];
  }
  return (fallbackDia || '').trim();
}

export function formatFeriaWeeklySchedule(params: {
  dow?: number | null;
  h0?: number | null;
  h1?: number | null;
  dia?: string;
  horario?: string;
  lang?: 'es' | 'en' | 'pt';
}): string {
  const { dow, h0, h1, dia, horario, lang = 'es' } = params;
  if (typeof dow === 'number' && Number.isInteger(dow) && dow >= 0 && dow <= 6) {
    const labels = FERIA_WEEKLY_DAY_LABELS_BY_LANG[lang] || FERIA_WEEKLY_DAY_LABELS_BY_LANG.es;
    const dayLabel = labels[dow];
    if (
      typeof h0 === 'number' &&
      typeof h1 === 'number' &&
      Number.isFinite(h0) &&
      Number.isFinite(h1) &&
      h0 >= 0 &&
      h0 < h1 &&
      h1 <= 24 * 60
    ) {
      return `${dayLabel} · ${fmtMinsHM(Math.round(h0))}–${fmtMinsHM(Math.round(h1))} h`;
    }
    const timeMatch = (horario || '').match(/\d{1,2}:\d{2}\s*[–-]\s*\d{1,2}:\d{2}(?:\s*h)?/i);
    if (timeMatch) {
      return `${dayLabel} · ${timeMatch[0].trim()}`;
    }
    return dayLabel;
  }
  return (horario || dia || '').trim();
}

export interface RegimeWindowResult {
  nowActive: boolean;
  activeMins: number;
  crossesIntoActive: boolean;
  firstOnMs: number | null;
  firstOffMs: number | null;
  nextOnMs: number | null; // either firstOnMs during stay, or next upcoming ON within +96h
  startMs: number;
  endMs: number;
}

export function evalRegimeWindow(
  regime: RegimeType,
  startMs: number,
  stayHours: number,
  holidays: Map<string, string>,
): RegimeWindowResult {
  const stepMs = 5 * 60_000;
  // Snap evaluation start down to 5-min grid for crisp transition times (07:00, 08:00, 13:00, 20:00, 21:00)
  const endMs = startMs + Math.round(stayHours * 60) * 60_000;
  const nowActive = isRegimeActiveAt(regime, startMs, holidays);
  let activeMins = 0;
  let firstOnMs: number | null = null;
  let firstOffMs: number | null = null;
  let prev = nowActive;

  // Align loop to exact 5-minute boundaries so 07:00 / 08:00 / 20:00 hits cleanly
  let t = startMs;
  while (t < endMs) {
    const nextBoundary = Math.min(endMs, Math.floor(t / stepMs) * stepMs + stepMs);
    const sliceMins = (nextBoundary - t) / 60_000;
    const active = isRegimeActiveAt(regime, t, holidays);
    if (active) activeMins += sliceMins;
    if (!prev && active && firstOnMs === null) firstOnMs = t;
    if (prev && !active && firstOffMs === null) firstOffMs = t;
    prev = active;
    t = nextBoundary;
  }

  let nextOnBeyond: number | null = null;
  if (!nowActive && firstOnMs === null) {
    // Scan up to 120 hours ahead (handles long weekends like Thu-Sun holidays!)
    const scanStep = 15 * 60_000;
    const scanStart = Math.ceil(endMs / scanStep) * scanStep;
    const scanLimit = startMs + 120 * 3600_000;
    for (let st = scanStart; st < scanLimit; st += scanStep) {
      if (isRegimeActiveAt(regime, st, holidays)) {
        nextOnBeyond = st;
        break;
      }
    }
  }

  return {
    nowActive,
    activeMins: Math.round(activeMins),
    crossesIntoActive: !nowActive && firstOnMs !== null,
    firstOnMs,
    firstOffMs,
    nextOnMs: firstOnMs !== null ? firstOnMs : nextOnBeyond,
    startMs,
    endMs,
  };
}

export interface BlinkayCost {
  billMins: number;
  simple: number;
  progresiva: number;
  progresivaSteps: string;
}

/** Exact CABA Blinkay rates (Base $1.000/h, Progresiva +30%/h up to 4th hour: $1000 / $1300 / $1690 / $2197, 15-min minimum). */
export function calcBlinkayCost(paidMins: number): BlinkayCost {
  if (paidMins <= 0) {
    return { billMins: 0, simple: 0, progresiva: 0, progresivaSteps: 'Sin cobro ($0)' };
  }
  const billMins = Math.max(15, Math.ceil(paidMins / 5) * 5);
  const simple = Math.round((billMins / 60) * 1000);
  const rates = [1000, 1300, 1690, 2197];
  let rem = billMins;
  let progresiva = 0;
  const parts: string[] = [];
  for (let h = 0; rem > 0; h++) {
    const chunk = Math.min(60, rem);
    const rate = rates[Math.min(h, 3)];
    const cost = Math.round((chunk / 60) * rate);
    progresiva += cost;
    if (parts.length < 4) parts.push(`+$${cost.toLocaleString('es-AR')}`);
    rem -= chunk;
  }
  if (billMins > 240) parts.push('…');
  return { billMins, simple, progresiva, progresivaSteps: parts.join(' · ') };
}

export interface VeredaEvaluation {
  color: string;
  dashed: boolean;
  headline: string;
  detail: string;
  severity: 'ok' | 'temp' | 'warn' | 'danger' | 'paid';
  nextChangeMs: number | null;
  crossesChange: boolean;
  regimeKind: 'free24' | 'perm' | 'ave_now' | 'ave_cross' | 'ave_temp' | 'med_now' | 'med_cross' | 'med_temp';
  paidMins: number;
  estCost: number;
}

export const RULE_LABELS: Record<RuleCode, string> = {
  0: 'Permitido 24 h (Gratis)',
  1: 'Avenida · Prohibido hábiles 7–21 h',
  2: 'Prohibido 24 h',
  3: 'Prohibido hábiles 7–21 h (excepción)',
  4: 'Permitido 24 h (45°/90°/paralelo ciclovía)',
  5: 'Medido · Tarifa Simple (Blinkay)',
  6: 'Medido · Tarifa Progresiva (Blinkay)',
};

export function evaluateVeredaWindow(
  rule: RuleCode,
  startMs: number,
  stayHours: number,
  holidays: Map<string, string>,
  referenceMs: number = startMs,
  conv: number = 0,
): VeredaEvaluation {
  if (rule === 2) {
    if (conv === 1) {
      return {
        color: '#ef4444',
        dashed: false,
        headline: 'PROHIBIDO 24 h · CALLE DE CONVIVENCIA (solo dársenas)',
        detail:
          'Ley 2.148 Art. 7.1.9 inc. a: en calles de convivencia está prohibido estacionar las 24 h en ambas aceras (sin cartel), salvo en dársenas expresamente demarcadas.',
        severity: 'danger',
        nextChangeMs: null,
        crossesChange: false,
        regimeKind: 'perm',
        paidMins: 0,
        estCost: 0,
      };
    }
    if (conv === 2) {
      return {
        color: '#ef4444',
        dashed: false,
        headline: 'PROHIBIDO 24 h · CALLE PEATONAL',
        detail:
          'Ley 2.148 Art. 7.1.9 inc. a y Art. 7.1.12: calle peatonal, prohibido circular y estacionar las 24 h (sin necesidad de cartel).',
        severity: 'danger',
        nextChangeMs: null,
        crossesChange: false,
        regimeKind: 'perm',
        paidMins: 0,
        estCost: 0,
      };
    }
    if (conv === 3) {
      return {
        color: '#ef4444',
        dashed: false,
        headline: 'CALLE DE CONVIVENCIA · SOLO DÁRSENAS DEMARCADAS',
        detail:
          'Ley 2.148 Art. 7.1.9 inc. a: prohibido estacionar sobre la calzada 24 h; únicamente se admite dentro de las dársenas/bahías expresamente demarcadas.',
        severity: 'danger',
        nextChangeMs: null,
        crossesChange: false,
        regimeKind: 'perm',
        paidMins: 0,
        estCost: 0,
      };
    }
    return {
      color: '#ef4444',
      dashed: false,
      headline: 'PROHIBIDO 24 h',
      detail: 'Prohibición permanente las 24 h (riesgo de multa o acarreo).',
      severity: 'danger',
      nextChangeMs: null,
      crossesChange: false,
      regimeKind: 'perm',
      paidMins: 0,
      estCost: 0,
    };
  }
  if (rule === 0 || rule === 4) {
    return {
      color: rule === 4 ? '#14b8a6' : '#10b981',
      dashed: false,
      headline: rule === 4 ? 'PERMITIDO 24 h (45°/90°/paralelo)' : 'PERMITIDO 24 h (Gratis)',
      detail: 'Sin vencimiento horario ni tarifa medida (revisá entradas de garaje, esquinas y paradas).',
      severity: 'ok',
      nextChangeMs: null,
      crossesChange: false,
      regimeKind: 'free24',
      paidMins: 0,
      estCost: 0,
    };
  }
  if (rule === 1 || rule === 3) {
    const w = evalRegimeWindow('ave', startMs, stayHours, holidays);
    if (w.nowActive) {
      return {
        color: '#f59e0b',
        dashed: false,
        headline: 'PROHIBIDO AHORA (hábiles 7–21 h)',
        detail: w.firstOffMs ? `Se libera a las ${fmtArtHM(w.firstOffMs)} hs.` : 'Prohibido durante toda tu estadía.',
        severity: 'danger',
        nextChangeMs: w.firstOffMs,
        crossesChange: false,
        regimeKind: 'ave_now',
        paidMins: 0,
        estCost: 0,
      };
    }
    if (w.crossesIntoActive && w.firstOnMs !== null) {
      return {
        color: '#f97316',
        dashed: true,
        headline: `⚠ LIBRE AHORA · PROHIBIDO DESDE ${fmtArtShort(w.firstOnMs, referenceMs)}`,
        detail: `Tu estadía (${stayHours} h) supera la ventana libre: desde ${fmtArtShort(w.firstOnMs, referenceMs)} pasa a PROHIBIDO (riesgo de grúa).`,
        severity: 'warn',
        nextChangeMs: w.firstOnMs,
        crossesChange: true,
        regimeKind: 'ave_cross',
        paidMins: 0,
        estCost: 0,
      };
    }
    return {
      color: '#84cc16',
      dashed: true,
      headline: `⏱ LIBRE TEMPORAL${w.nextOnMs ? ` (hasta ${fmtArtShort(w.nextOnMs, referenceMs)})` : ''}`,
      detail: `Cubierto durante tus ${stayHours} h, pero vuelve a prohibirse ${w.nextOnMs ? fmtArtShort(w.nextOnMs, referenceMs) : 'el próximo día hábil 07:00'}.`,
      severity: 'temp',
      nextChangeMs: w.nextOnMs,
      crossesChange: false,
      regimeKind: 'ave_temp',
      paidMins: 0,
      estCost: 0,
    };
  }

  // rule 5 (Simple) or 6 (Progresiva)
  const isProg = rule === 6;
  const w = evalRegimeWindow('med', startMs, stayHours, holidays);
  const cost = calcBlinkayCost(w.activeMins);
  const estCost = isProg ? cost.progresiva : cost.simple;
  const lbl = isProg ? 'Tarifa Progresiva (+30%/h)' : 'Tarifa Simple ($1.000/h)';
  const convBaySuffix =
    conv === 3
      ? ' Calle de convivencia: estacioná únicamente dentro de las dársenas/sector demarcado.'
      : '';

  if (w.nowActive) {
    return {
      color: isProg ? '#8b5cf6' : '#3b82f6',
      dashed: false,
      headline: `MEDIDO AHORA · ${lbl}`,
      detail: `Tiempo pago: ${fmtDuration(w.activeMins)} → estimado $${estCost.toLocaleString('es-AR')}${w.firstOffMs ? ` (gratis desde ${fmtArtHM(w.firstOffMs)})` : ''}.${convBaySuffix}`,
      severity: 'paid',
      nextChangeMs: w.firstOffMs ?? w.endMs,
      crossesChange: false,
      regimeKind: 'med_now',
      paidMins: w.activeMins,
      estCost,
    };
  }
  if (w.crossesIntoActive && w.firstOnMs !== null) {
    return {
      color: isProg ? '#c026d3' : '#0ea5e9',
      dashed: true,
      headline: `⚠ GRATIS HASTA ${fmtArtShort(w.firstOnMs, referenceMs)} · LUEGO BLINKAY`,
      detail: `Tu estadía (${stayHours} h) cruza el inicio del medido (${fmtArtShort(w.firstOnMs, referenceMs)}): ${fmtDuration(w.activeMins)} pagos (~$${estCost.toLocaleString('es-AR')}).${convBaySuffix}`,
      severity: 'warn',
      nextChangeMs: w.firstOnMs,
      crossesChange: true,
      regimeKind: 'med_cross',
      paidMins: w.activeMins,
      estCost,
    };
  }
  return {
    color: '#84cc16',
    dashed: true,
    headline: `⏱ GRATIS EN TU VENTANA${w.nextOnMs ? ` (Medido ${fmtArtShort(w.nextOnMs, referenceMs)})` : ''}`,
    detail: `Sin costo durante tus ${stayHours} h. Si extendés después de ${w.nextOnMs ? fmtArtShort(w.nextOnMs, referenceMs) : 'las 08:00'}, debés activar Blinkay.${convBaySuffix}`,
    severity: 'temp',
    nextChangeMs: w.nextOnMs,
    crossesChange: false,
    regimeKind: 'med_temp',
    paidMins: 0,
    estCost: 0,
  };
}

const RE_AV_END = /\bAV\.?$/i;
const RE_AV_START = /^AV\.?\b/i;
const RE_DR_END = /,\s*DR\.?$/i;
const RE_GRAL_END = /,\s*GRAL\.?$/i;
const RE_TTE_GRAL_END = /,\s*TTE\.?\s*GRAL\.?$/i;
const RE_TITLE_CASE = /(^|\s|\.)([a-zñáéíóúü])/g;
const RE_AV_NICE_START = /^Av\./i;
const RE_ALT_RANGE = /(\d+)\s*-\s*(\d+)/;
const RE_ALT_SINGLE = /(\d+)/;

const BLINKAY_ACCENT_RULES: ReadonlyArray<readonly [RegExp, string]> = Object.entries({
  AGUERO: 'Agüero',
  AGUSTIN: 'Agustín',
  ALVAREZ: 'Álvarez',
  AMENABAR: 'Amenábar',
  AMERICA: 'América',
  ANDRES: 'Andrés',
  ANGEL: 'Ángel',
  ARAOZ: 'Aráoz',
  ARCANGEL: 'Arcángel',
  ASUNCION: 'Asunción',
  AZCUENAGA: 'Azcuénaga',
  BALBIN: 'Balbín',
  BARTOLOME: 'Bartolomé',
  BEIRO: 'Beiró',
  BELEN: 'Belén',
  BOLIVAR: 'Bolívar',
  BOYACA: 'Boyacá',
  CAJON: 'Cajón',
  CERVINO: 'Cerviño',
  CESAR: 'César',
  CLINICA: 'Clínica',
  COLON: 'Colón',
  COMISARIA: 'Comisaría',
  CONCEPCION: 'Concepción',
  CONSTITUCION: 'Constitución',
  CORDOBA: 'Córdoba',
  CRISTOBAL: 'Cristóbal',
  DEAN: 'Deán',
  DIAZ: 'Díaz',
  EJERCITO: 'Ejército',
  'ENTRE RIOS': 'Entre Ríos',
  ESTACION: 'Estación',
  FELIU: 'Feliú',
  FELIX: 'Félix',
  FERNANDEZ: 'Fernández',
  GARCIA: 'García',
  GASCON: 'Gascón',
  GOMEZ: 'Gómez',
  GONZALEZ: 'González',
  GUEMES: 'Güemes',
  GUTIERREZ: 'Gutiérrez',
  HECTOR: 'Héctor',
  HERNANDEZ: 'Hernández',
  HEROES: 'Héroes',
  HIPOLITO: 'Hipólito',
  ITAU: 'Itaú',
  JARDIN: 'Jardín',
  JERONIMO: 'Jerónimo',
  JIMENEZ: 'Jiménez',
  JOAQUIN: 'Joaquín',
  JOSE: 'José',
  JUAREZ: 'Juárez',
  JULIAN: 'Julián',
  LINEA: 'Línea',
  LOPEZ: 'López',
  MAIPU: 'Maipú',
  MARIA: 'María',
  MARMOL: 'Mármol',
  MARTIN: 'Martín',
  MARTINEZ: 'Martínez',
  MATIAS: 'Matías',
  MEDICO: 'Médico',
  MELIAN: 'Melián',
  MENDEZ: 'Méndez',
  MEXICO: 'México',
  MUNIZ: 'Muñiz',
  NESTOR: 'Néstor',
  NICOLAS: 'Nicolás',
  NUNEZ: 'Núñez',
  OLAZABAL: 'Olazábal',
  ORTUZAR: 'Ortúzar',
  PARANA: 'Paraná',
  PENA: 'Peña',
  PEREZ: 'Pérez',
  PERON: 'Perón',
  PERU: 'Perú',
  POLICLINICO: 'Policlínico',
  POTOSI: 'Potosí',
  PUEYRREDON: 'Pueyrredón',
  RAMIREZ: 'Ramírez',
  RAMON: 'Ramón',
  RAUL: 'Raúl',
  REPUBLICA: 'República',
  RODRIGUEZ: 'Rodríguez',
  RUBEN: 'Rubén',
  SAENZ: 'Sáenz',
  'SAENZ PENA': 'Sáenz Peña',
  'SAN CRISTOBAL': 'San Cristóbal',
  'SAN MARTIN': 'San Martín',
  'SAN NICOLAS': 'San Nicolás',
  SANCHEZ: 'Sánchez',
  'SANTA FE': 'Santa Fe',
  SARANDI: 'Sarandí',
  SEBASTIAN: 'Sebastián',
  SIMON: 'Simón',
  SOLIS: 'Solís',
  SUAREZ: 'Suárez',
  SUPERI: 'Superí',
  TACUARI: 'Tacuarí',
  TOMAS: 'Tomás',
  TUCUMAN: 'Tucumán',
  VALENTIN: 'Valentín',
  VAZQUEZ: 'Vázquez',
  VELEZ: 'Vélez',
  VICTOR: 'Víctor',
  YAPEYU: 'Yapeyú',
}).map(([k, v]) => [new RegExp(`\\b${k}\\b`, 'gi'), v] as const);

const TITLE_PREFIX_MAP: ReadonlyArray<readonly [RegExp, string]> = [
  [/^(?:TTE\.?|TENIENTE)\s*(?:GRAL\.?|GENERAL)$/i, 'Tte. Gral.'],
  [/^(?:DR\.?|DOCTOR)$/i, 'Dr.'],
  [/^(?:DRA\.?|DOCTORA)$/i, 'Dra.'],
  [/^(?:GRAL\.?|GENERAL)$/i, 'Gral.'],
  [/^(?:TTE\.?|TENIENTE)$/i, 'Tte.'],
  [/^(?:TCNEL\.?|TENIENTE\s+CORONEL)$/i, 'Tcnel.'],
  [/^(?:CNEL\.?|CORONEL)$/i, 'Cnel.'],
  [/^(?:ING\.?|INGENIERO)$/i, 'Ing.'],
  [/^(?:PRES\.?|PTE\.?|PRESIDENTE)$/i, 'Pres.'],
  [/^(?:ALMTE\.?|ALTE\.?|ALMIRANTE)$/i, 'Almte.'],
  [/^(?:BRIG\.?|BRIGADIER)$/i, 'Brig.'],
  [/^(?:MCAL\.?|MARISCAL)$/i, 'Mcal.'],
  [/^(?:CDRO\.?|COMODORO)$/i, 'Cdro.'],
  [/^(?:CAP\.?|CAPITAN|CAPITÁN)$/i, 'Cap.'],
  [/^(?:CMTE\.?|CTE\.?|COMANDANTE)$/i, 'Cmte.'],
  [/^COM\.?$/i, 'Com.'],
  [/^(?:GDOR\.?|GOBERNADOR)$/i, 'Gdor.'],
  [/^(?:INT\.?|INTENDENTE)$/i, 'Int.'],
  [/^(?:MONS\.?|MONSENOR|MONSEÑOR)$/i, 'Mons.'],
  [/^(?:PBRO\.?|PRESBITERO|PRESBÍTERO)$/i, 'Pbro.'],
  [/^(?:PROF\.?|PROFESOR)$/i, 'Prof.'],
  [/^(?:SGTO\.?|SARGENTO)$/i, 'Sgto.'],
  [/^MY\.?$/i, 'My.'],
  [/^FRAY$/i, 'Fray'],
  [/^VIRREY$/i, 'Virrey'],
  [/^SOLD\.?$/i, 'Sold.'],
];

const RE_TRAILING_TITLE =
  /\s+((?:TTE\.?|TENIENTE)\s*(?:GRAL\.?|GENERAL)|DR\.?|DOCTOR|DRA\.?|DOCTORA|GRAL\.?|GENERAL|TTE\.?|TENIENTE|TCNEL\.?|CNEL\.?|CORONEL|ING\.?|INGENIERO|PRES\.?|PTE\.?|PRESIDENTE|ALMTE\.?|ALTE\.?|ALMIRANTE|BRIG\.?|MCAL\.?|MARISCAL|CDRO\.?|COMODORO|CAP\.?|CMTE\.?|CTE\.?|GDOR\.?|INT\.?|MONS\.?|PBRO\.?|PROF\.?|SGTO\.?|VIRREY)$/i;
const RE_ROAD_END = /\b(AVDA\.?|AV\.?|AVENIDA|BV\.?|BOULEVARD|PJE\.?|PASAJE)$/i;
const RE_ROAD_START = /^(AVDA\.?|AV\.?|AVENIDA|BV\.?|BOULEVARD|PJE\.?|PASAJE)\s+/i;
const RE_TRAILING_NUM = /^(.+?)\s+(\d{1,5}(?:\s*[-–]\s*\d{1,5})?(?:\s+(?:PB|PISO|\d+°?\s*PISO))?)$/i;
const RE_NUM_PRECEDED_BY_PREP = /\b(?:DE|DEL|N°|Nº|NRO\.?)$/i;
const RE_JAMMED_NUM = /([A-Za-zÀ-ÿ.])(\d{1,5})$/;
const RE_LEADING_HOUSE_NUM = /^(\d{1,5})\s+([A-Za-zÀ-ÿ].+)$/;
const RE_DATE_STREET_START = /^\d{1,2}\s+(?:DE\s+|ORIENTALES\b)/i;
const RE_NON_STREET_DESC = /^(?:BOCA\s+\d+|ACCESO\b|ENTRADA\b|SALIDA\b|AND[EÉ]N\b|PLATAFORMA\b)/i;
const RE_ENTRE_CLAUSE = /^(.+?)(?:,\s*|\s+)entre\s+(.+?)\s+y\s+(.+?)\.?$/i;
const LOWER_CONNECTORS = new Set(['de', 'del', 'la', 'las', 'los', 'y', 'e', 'al', 'a', 'en', 'entre']);
const KEEP_UPPER_TOKENS = new Set([
  'FIAB',
  'GCBA',
  'REBAC',
  'UBA',
  'UTN',
  'OSM',
  'CABA',
  'S.A.',
  'S.A',
  'S.R.L.',
  'S.R.L',
  'S.A.S.',
  'S.A.S',
  'N°',
  'Nº',
  'PB',
  'I',
  'II',
  'III',
  'IV',
  'V',
  'VI',
  'VII',
  'VIII',
  'IX',
  'X',
  'A',
  'B',
  'C',
  'D',
  'E',
  'H',
]);

function canonicalRoadPrefix(token: string): string {
  const up = token.toUpperCase().replace(/\.$/, '');
  if (up === 'AV' || up === 'AVDA' || up === 'AVENIDA') return 'Av.';
  if (up === 'BV' || up === 'BOULEVARD') return 'Bv.';
  if (up === 'PJE' || up === 'PASAJE') return 'Pje.';
  return token;
}

function matchExactTitle(token: string): string | null {
  const clean = token.trim();
  for (const [re, label] of TITLE_PREFIX_MAP) {
    if (re.test(clean)) return label;
  }
  return null;
}

function applySpanishTitleCase(raw: string): string {
  let nice = raw
    .toLowerCase()
    .replace(RE_TITLE_CASE, (_m, p1: string, p2: string) => p1 + p2.toUpperCase());
  for (const [re, replacement] of BLINKAY_ACCENT_RULES) {
    nice = nice.replace(re, replacement);
  }
  const words = nice.split(/\s+/).filter(Boolean);
  return words
    .map((w, idx) => {
      const up = w.toUpperCase();
      if (KEEP_UPPER_TOKENS.has(up)) {
        if (up === 'S.R.L' || up === 'S.R.L.') return 'S.R.L.';
        if (up === 'S.A' || up === 'S.A.') return 'S.A.';
        if (up === 'S.A.S' || up === 'S.A.S.') return 'S.A.S.';
        return up;
      }
      const low = w.toLowerCase();
      if (idx > 0 && LOWER_CONNECTORS.has(low)) return low;
      return w;
    })
    .join(' ');
}

/**
 * Formats an inverted GCBA street name into natural Spanish reading order:
 * e.g. "Anchorena, Tomas Manuel De, Dr." -> "Dr. Tomás Manuel de Anchorena",
 *      "PERON, JUAN DOMINGO, TTE. GENERAL" -> "Tte. Gral. Juan Domingo Perón",
 *      "GIANANTONIO, CARLOS A. DR." -> "Dr. Carlos A. Gianantonio",
 *      "ARREDONDO, VIRREY" -> "Virrey Arredondo",
 *      "Gomez, Valentin" -> "Valentín Gómez",
 *      "JUSTO, JUAN B. AV." -> "Av. Juan B. Justo".
 */
export function formatCabaStreetName(rawStreet: string): string {
  let s = (rawStreet || '').trim().replace(/\s+/g, ' ');
  if (!s) return '';
  if (RE_NON_STREET_DESC.test(s)) return s;

  let roadPrefix = '';
  const mRoadStart = s.match(RE_ROAD_START);
  if (mRoadStart) {
    roadPrefix = canonicalRoadPrefix(mRoadStart[1]);
    s = s.slice(mRoadStart[0].length).trim();
  }
  const mRoadEnd = s.match(RE_ROAD_END);
  if (mRoadEnd) {
    if (!roadPrefix) roadPrefix = canonicalRoadPrefix(mRoadEnd[1]);
    s = s.slice(0, s.length - mRoadEnd[0].length).replace(/,\s*$/, '').trim();
  }

  let titlePrefix = '';
  if (s.includes(',')) {
    const parts = s.split(',').map((x) => x.trim()).filter(Boolean);
    while (parts.length >= 2) {
      const maybeTitle = matchExactTitle(parts[parts.length - 1]);
      if (maybeTitle) {
        titlePrefix = titlePrefix ? `${maybeTitle} ${titlePrefix}` : maybeTitle;
        parts.pop();
      } else {
        break;
      }
    }
    if (parts.length >= 2) {
      let given = parts.slice(1).join(' ').trim();
      const mTrailTitle = given.match(RE_TRAILING_TITLE);
      if (mTrailTitle) {
        const matched = matchExactTitle(mTrailTitle[1]);
        if (matched) {
          titlePrefix = titlePrefix ? `${titlePrefix} ${matched}` : matched;
          given = given.slice(0, given.length - mTrailTitle[0].length).trim();
        }
      }
      s = `${given} ${parts[0]}`.trim();
    } else if (parts.length === 1) {
      s = parts[0];
    }
  } else {
    const mTrailTitle = s.match(RE_TRAILING_TITLE);
    if (mTrailTitle) {
      const matched = matchExactTitle(mTrailTitle[1]);
      if (matched) {
        titlePrefix = matched;
        s = s.slice(0, s.length - mTrailTitle[0].length).trim();
      }
    }
  }

  const niceCore = applySpanishTitleCase(s);
  return [roadPrefix, titlePrefix, niceCore].filter(Boolean).join(' ').replace(/\s+/g, ' ').trim();
}

function formatSingleAddressAtom(atom: string): string {
  let clean = atom.trim().replace(/\s+/g, ' ').replace(/\.$/, '').trim();
  if (!clean) return '';
  if (RE_NON_STREET_DESC.test(clean)) return clean;

  // Separate jammed digits like "Alvear, Marcelo T. De1705" -> "Alvear, Marcelo T. De 1705"
  clean = clean.replace(RE_JAMMED_NUM, '$1 $2');

  // US-style leading house number from Ecobici GBFS ("1501 Sarmiento" -> "Sarmiento 1501"),
  // protecting date-named streets like "11 de Septiembre" / "25 de Mayo" / "33 Orientales".
  const mLead = clean.match(RE_LEADING_HOUSE_NUM);
  if (mLead && !RE_DATE_STREET_START.test(clean)) {
    const street = formatCabaStreetName(mLead[2]);
    return `${street} ${mLead[1]}`.trim();
  }

  const mNum = clean.match(RE_TRAILING_NUM);
  if (mNum && (mNum[1].includes(',') || !RE_NUM_PRECEDED_BY_PREP.test(mNum[1].trim()))) {
    const street = formatCabaStreetName(mNum[1]);
    return `${street} ${mNum[2]}`.trim();
  }
  return formatCabaStreetName(clean);
}

/**
 * Formats a full CABA address (single, dual with " / ", Ecobici with " & ",
 * FIAB "entre ... y ...", or split street + altura) into natural Spanish order.
 */
export function formatCabaAddress(rawAddress: string, rawAltura = ''): string {
  const cleanAddr = (rawAddress || '').trim().replace(/\s+/g, ' ');
  const cleanAlt = (rawAltura || '').trim().replace(/\s+/g, ' ');
  if (!cleanAddr && !cleanAlt) return '';

  if (cleanAlt) {
    const street = formatCabaStreetName(cleanAddr);
    return [street, cleanAlt].filter(Boolean).join(' ').trim();
  }

  if (RE_NON_STREET_DESC.test(cleanAddr)) return cleanAddr;

  // Dual addresses separated by " / " (e.g. university/school entrances)
  if (cleanAddr.includes(' / ')) {
    return cleanAddr
      .split(/\s+\/\s+/)
      .map((part) => formatCabaAddress(part))
      .filter(Boolean)
      .join(' / ');
  }

  // FIAB "Cerrito 900, entre Paraguay y Alvear, Marcelo T. de"
  const mEntre = cleanAddr.match(RE_ENTRE_CLAUSE);
  if (mEntre) {
    const main = formatSingleAddressAtom(mEntre[1]);
    const a = formatCabaStreetName(mEntre[2]);
    const b = formatCabaStreetName(mEntre[3]);
    return `${main}, entre ${a} y ${b}`.trim();
  }

  // Ecobici intersections "209 Misiones & Alsina, Adolfo" -> "Misiones 209 y Adolfo Alsina"
  if (cleanAddr.includes(' & ')) {
    return cleanAddr
      .split(/\s+&\s+/)
      .map((part) => formatSingleAddressAtom(part))
      .filter(Boolean)
      .join(' y ');
  }

  return formatSingleAddressAtom(cleanAddr);
}

/** Formats CABA barrio names with proper Spanish accents & connectors. */
export function formatCabaBarrio(rawBarrio: string): string {
  const clean = (rawBarrio || '').trim().replace(/\s+/g, ' ');
  if (!clean) return '';
  if (/^agronomia$/i.test(clean)) return 'Agronomía';
  return applySpanishTitleCase(clean);
}

function isMostlyUpper(s: string): boolean {
  const letters = s.replace(/[^A-Za-zÀ-ÿ]/g, '');
  if (letters.length < 3) return false;
  const uppers = letters.replace(/[^A-ZÁÉÍÓÚÜÑ]/g, '').length;
  return uppers / letters.length >= 0.72;
}

/**
 * Formats POI/entity names (schools, subte stations, decks, Ecobici, etc.)
 * converting ALL-CAPS segments to natural Spanish Title Case while keeping
 * mixed-case names and known acronyms (FIAB, S.R.L., S.A., Subte lines) intact.
 */
export function formatCabaPlaceName(rawName: string): string {
  const clean = (rawName || '').trim().replace(/\s+/g, ' ');
  if (!clean) return '';
  return clean
    .split(/\s*·\s*/)
    .map((seg) => {
      const t = seg.trim();
      if (!t) return '';
      if (/^FIAB\b/i.test(t)) return t.replace(/^fiab/i, 'FIAB');
      if (isMostlyUpper(t)) {
        // Handle "CALLAO - MAESTRO ALFREDO BRAVO" dash-separated sub-segments
        if (t.includes(' - ')) {
          return t
            .split(/\s+-\s+/)
            .map((p) => applySpanishTitleCase(p))
            .join(' - ');
        }
        return applySpanishTitleCase(t);
      }
      // Restore common missing accents in mixed-case place names (e.g. "Banco Itau" -> "Banco Itaú")
      let out = t;
      for (const [re, replacement] of BLINKAY_ACCENT_RULES) {
        if (re.test(out)) {
          out = out.replace(re, (m) => {
            if (m === m.toLowerCase()) return replacement.toLowerCase();
            return replacement;
          });
        }
      }
      return out;
    })
    .filter(Boolean)
    .join(' · ');
}

/**
 * Produces a clean Garage title without repeating raw GCBA inverted street addresses
 * (e.g., "Garage PERON, JUAN DOMINGO, TTE. GENERAL 3389" -> "Garaje comercial").
 */
export function formatGarageTitle(nombre: string, dir: string, tipo: string): string {
  const cleanNombre = (nombre || '').trim().replace(/\s+/g, ' ');
  const cleanDir = (dir || '').trim().replace(/\s+/g, ' ');
  const cleanTipo = (tipo || '').trim().replace(/\s+/g, ' ');
  const normalizedTipo = cleanTipo
    ? cleanTipo.replace(/\bGarage\b/gi, 'Garaje')
    : 'Garaje comercial';

  if (!cleanNombre) return normalizedTipo;
  const lowNom = cleanNombre.toLowerCase();
  const lowDir = cleanDir.toLowerCase();
  if (
    lowNom === 'estacionamiento / garage' ||
    lowNom === 'garage comercial' ||
    lowNom === 'garage' ||
    (lowDir && (lowNom === lowDir || lowNom === `garage ${lowDir}` || lowNom === `garaje ${lowDir}`)) ||
    /^garage\s+[A-Z0-9,.\s]+$/.test(cleanNombre)
  ) {
    return normalizedTipo;
  }
  return formatCabaPlaceName(cleanNombre);
}

/**
 * Picks the best address string for a Cajón especial, avoiding generic labels
 * like "Cajón Motos" when `calle` holds the actual street name.
 */
export function resolveCajonAddress(label: string, calle: string): string {
  const lbl = (label || '').trim();
  const cl = (calle || '').trim();
  const isGenericLabel =
    !lbl ||
    /^(?:caj[oó]n(?:\s+(?:azul|motos|exclusivo))?|parada(?:\s+de)?\s+taxis?|carga\s+y\s+descarga)$/i.test(lbl);
  return formatCabaAddress(isGenericLabel ? cl : lbl);
}

/**
 * Splits a Vía Restringida into a unified element-type title and clean street/corridor subtitle.
 */
export function resolveViaTitleAndSubtitle(
  kind: string,
  nombre: string,
  horario: string,
): { title: string; subtitle: string } {
  const cleanNom = (nombre || '').trim();
  const lowHor = (horario || '').toLowerCase();
  let title = 'Vía restringida';
  if (kind === 'carril_exclusivo') {
    title = 'Carril Exclusivo';
  } else if (kind === 'convivencia') {
    title = lowHor.includes('peatonal') ? 'Calle peatonal' : 'Calle de convivencia';
  } else if (kind === 'puente_tunel') {
    title = 'Puente / Túnel';
  }
  const stripped = cleanNom
    .replace(/^Carril\s+Exclusivo(?:\s*·\s*|\s+)/i, '')
    .replace(/^Calle\s+(?:de\s+convivencia|peatonal)(?:\s*·\s*|\s+)/i, '')
    .trim();
  const subtitle = stripped ? formatCabaStreetName(stripped) : '';
  return { title, subtitle };
}

/** Normalize GCBA callejero street ("JUSTO, JUAN B. AV.", "1301 - 1399") to Blinkay search format ("Av. Juan B. Justo 1351"). */
export function normalizeStreetForBlinkay(rawCalle: string, rawAlt: string): string {
  let s = (rawCalle || '').trim();
  const isAv = RE_AV_END.test(s) || RE_AV_START.test(s);
  s = s
    .replace(RE_AV_END, '')
    .replace(RE_DR_END, '')
    .replace(RE_GRAL_END, '')
    .replace(RE_TTE_GRAL_END, '')
    .trim();
  if (s.includes(',')) {
    const parts = s.split(',').map((x) => x.trim()).filter(Boolean);
    if (parts.length >= 2) s = `${parts[1]} ${parts[0]}`;
  }
  let nice = s
    .toLowerCase()
    .replace(RE_TITLE_CASE, (_m, p1: string, p2: string) => p1 + p2.toUpperCase());
  for (const [re, replacement] of BLINKAY_ACCENT_RULES) {
    nice = nice.replace(re, replacement);
  }
  if (isAv && !RE_AV_NICE_START.test(nice)) nice = `Av. ${nice}`;

  let numStr = '';
  const m = (rawAlt || '').match(RE_ALT_RANGE);
  if (m) {
    const a = parseInt(m[1], 10);
    const b = parseInt(m[2], 10);
    let mid = Math.round((a + b) / 2);
    if (a % 2 !== mid % 2) mid += 1;
    numStr = ` ${mid}`;
  } else {
    const m1 = (rawAlt || '').match(RE_ALT_SINGLE);
    if (m1) numStr = ` ${m1[1]}`;
  }
  return `${nice}${numStr}`.trim();
}

/**
 * Returns true if the selected map feature belongs to a currently visible layer
 * (and passes the `onlyMapillaryAlerts` filter when active).
 */
export function isSelectedFeatureVisibleInLayers(
  selected: SelectedFeature,
  layers: LayerVisibility,
): boolean {
  if (!selected) return false;
  switch (selected.type) {
    case 'vereda':
      return layers.veredas && (!layers.onlyMapillaryAlerts || Number(selected.props.mcnf || 0) === 2);
    case 'bus':
      return layers.busZones;
    case 'garage':
      return layers.garages;
    case 'cajon':
      return layers.cajones;
    case 'entorno':
      return layers.entornos;
    case 'zona_restringida':
    case 'via_restringida':
      return layers.zonasRestringidas;
    case 'extra_urbano':
      return layers.extrasUrbanos;
    case 'mapillary':
      return layers.mapillary;
    case 'report':
      return layers.community;
    case 'delito_automotor':
      return layers.delitoAutomotor;
    case 'riesgo_hidrico':
      return layers.riesgoHidrico;
    case 'corte_obra':
      return layers.cortesTransito;
    case 'contenedor':
      return layers.contenedores;
    case 'playa_publica':
      return layers.playasPublicas;
    case 'camara_control':
      return layers.camarasControl;
    case 'cargador_ev':
      return layers.cargadoresEv;
    case 'arbolado_riesgo':
      return layers.arboladoRiesgo;
    case 'estadio_acarreo':
      return layers.estadiosAcarreo;
    case 'ochava':
      return layers.ochavas;
    case 'driveway':
      return layers.driveways;
    case 'reserva_5m':
      return layers.reservas5m;
  }
}

export interface ComputedAlarmTarget {
  eventAtMs: number;
  triggerAtMs: number;
  isRuleChange: boolean;
  isCustomTime: boolean;
  ruleChangeEarlierMs: number | null;
}

/**
 * Computes the next actionable reminder timestamp for a parking session.
 * Matches Dart `computeSessionAlarmTarget` 1:1:
 * - `'custom_time'`: exact user-chosen timestamp (with warning if rule changes earlier)
 * - `'rule_change'`: prioritizes nextChangeMs, falling back to planned stay end
 * - `'auto'` (default): picks the earliest future deadline between rule change and planned stay end
 */
export function computeSessionAlarmTarget(
  session: Pick<
    import('../types/parking').ParkingSession,
    | 'active'
    | 'reminderEnabled'
    | 'parkedAtMs'
    | 'stayHours'
    | 'nextChangeMs'
    | 'reminderLeadMin'
    | 'plannedEndMs'
    | 'alarmMode'
    | 'customAlarmAtMs'
  >,
  nowMs: number,
): ComputedAlarmTarget | null {
  if (!session.active || !session.reminderEnabled) return null;

  const stayEndMs =
    session.plannedEndMs && session.plannedEndMs > session.parkedAtMs
      ? session.plannedEndMs
      : session.stayHours > 0
        ? session.parkedAtMs + Math.round(session.stayHours * 3600_000)
        : 0;

  const hasRuleChange = session.nextChangeMs > nowMs;
  const hasStayEnd = stayEndMs > nowMs;
  const mode = session.alarmMode || 'auto';

  if (mode === 'custom_time') {
    const customMs = session.customAlarmAtMs || 0;
    if (customMs > nowMs) {
      const eventAtMs = hasStayEnd && stayEndMs >= customMs ? stayEndMs : customMs;
      const ruleEarlier =
        hasRuleChange && session.nextChangeMs <= customMs ? session.nextChangeMs : null;
      return {
        eventAtMs,
        triggerAtMs: customMs,
        isRuleChange: false,
        isCustomTime: true,
        ruleChangeEarlierMs: ruleEarlier,
      };
    }
  }

  let eventAtMs: number | null = null;
  let isRuleChange = false;

  if (mode === 'rule_change') {
    if (hasRuleChange) {
      eventAtMs = session.nextChangeMs;
      isRuleChange = true;
    } else if (hasStayEnd) {
      eventAtMs = stayEndMs;
      isRuleChange = false;
    }
  } else {
    if (hasRuleChange && hasStayEnd) {
      if (session.nextChangeMs <= stayEndMs) {
        eventAtMs = session.nextChangeMs;
        isRuleChange = true;
      } else {
        eventAtMs = stayEndMs;
        isRuleChange = false;
      }
    } else if (hasRuleChange) {
      eventAtMs = session.nextChangeMs;
      isRuleChange = true;
    } else if (hasStayEnd) {
      eventAtMs = stayEndMs;
      isRuleChange = false;
    }
  }

  if (eventAtMs === null) return null;

  const leadMs = Math.max(1, session.reminderLeadMin || 30) * 60_000;
  const rawTrigger = eventAtMs - leadMs;
  const triggerAtMs =
    rawTrigger > nowMs + 5000
      ? rawTrigger
      : eventAtMs > nowMs + 15000
        ? nowMs + 10000
        : eventAtMs;

  const ruleEarlier =
    !isRuleChange && hasRuleChange && session.nextChangeMs <= triggerAtMs
      ? session.nextChangeMs
      : null;

  return {
    eventAtMs,
    triggerAtMs,
    isRuleChange,
    isCustomTime: false,
    ruleChangeEarlierMs: ruleEarlier,
  };
}

