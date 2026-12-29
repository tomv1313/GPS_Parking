import type { HolidayItem, RuleCode } from '../types/parking';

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
  const [y, m, d] = isoDate.split('-').map(Number);
  const [hh, mm] = timeHHMM.split(':').map(Number);
  // UTC time = ART time + 3 hours
  return Date.UTC(y, (m || 1) - 1, d || 1, (hh || 0) + 3, mm || 0, 0, 0);
}

const DOW_SHORT = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];

export function fmtArtDayTag(epochMs: number): string {
  const p = toArtParts(epochMs);
  return `${DOW_SHORT[p.dow]} ${p.day}/${String(p.month).padStart(2, '0')}`;
}

export function fmtArtShort(epochMs: number, referenceMs?: number): string {
  const p = toArtParts(epochMs);
  const hm = `${String(p.hour).padStart(2, '0')}:${String(p.minute).padStart(2, '0')}`;
  const dayTag = `${DOW_SHORT[p.dow]} ${p.day}`;
  if (referenceMs !== undefined) {
    const ref = toArtParts(referenceMs);
    if (p.isoDate === ref.isoDate) return `Hoy ${dayTag} ${hm}`;
    const tomorrow = toArtParts(referenceMs + 86_400_000);
    if (p.isoDate === tomorrow.isoDate) return `Mañana ${dayTag} ${hm}`;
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

function getDayKindFromParts(
  p: ArtParts,
  holidays: Map<string, string>,
): 'weekday' | 'saturday' | 'holiday' {
  if (p.dow === 0 || holidays.has(p.isoDate)) return 'holiday';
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
  if (dow < 0 || dow > 6 || h1Min <= h0Min) {
    return { nowActive: false, crossesIntoActive: false, firstOnMs: null, firstOffMs: null };
  }
  const isAt = (ms: number) => {
    const p = toArtParts(ms);
    return p.dow === dow && p.minuteOfDay >= h0Min && p.minuteOfDay < h1Min;
  };
  const stepMs = 10 * 60_000;
  const endMs = startMs + Math.round(stayHours * 60) * 60_000;
  const nowActive = isAt(startMs);
  let prev = nowActive;
  let firstOnMs: number | null = null;
  let firstOffMs: number | null = null;
  let t = startMs;
  while (t < endMs) {
    const nextB = Math.min(endMs, Math.floor(t / stepMs) * stepMs + stepMs);
    const active = isAt(t);
    if (!prev && active && firstOnMs === null) firstOnMs = t;
    if (prev && !active && firstOffMs === null) firstOffMs = t;
    prev = active;
    t = nextB;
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

const FERIA_WEEKLY_DAY_LABELS = [
  'Todos los domingos',
  'Todos los lunes',
  'Todos los martes',
  'Todos los miércoles',
  'Todos los jueves',
  'Todos los viernes',
  'Todos los sábados',
] as const;

function fmtMinsHM(mins: number): string {
  const hh = String(Math.floor(mins / 60)).padStart(2, '0');
  const mm = String(mins % 60).padStart(2, '0');
  return `${hh}:${mm}`;
}

/**
 * Formats a FIAB street fair weekday. Only adds "Todos los <día>" when the fair
 * has a fixed constant weekly day (dow 0..6); otherwise returns the raw label untouched.
 */
export function formatFeriaWeeklyDay(dow?: number | null, fallbackDia?: string): string {
  if (typeof dow === 'number' && Number.isInteger(dow) && dow >= 0 && dow <= 6) {
    return FERIA_WEEKLY_DAY_LABELS[dow];
  }
  return (fallbackDia || '').trim();
}

export function formatFeriaWeeklySchedule(params: {
  dow?: number | null;
  h0?: number | null;
  h1?: number | null;
  dia?: string;
  horario?: string;
}): string {
  const { dow, h0, h1, dia, horario } = params;
  if (typeof dow === 'number' && Number.isInteger(dow) && dow >= 0 && dow <= 6) {
    const dayLabel = FERIA_WEEKLY_DAY_LABELS[dow];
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
  ALVAREZ: 'Álvarez',
  AMENABAR: 'Amenábar',
  ANGEL: 'Ángel',
  ARAOZ: 'Aráoz',
  AZCUENAGA: 'Azcuénaga',
  BALBIN: 'Balbín',
  BARTOLOME: 'Bartolomé',
  BEIRO: 'Beiró',
  BELEN: 'Belén',
  BOLIVAR: 'Bolívar',
  BOYACA: 'Boyacá',
  CERVINO: 'Cerviño',
  COLON: 'Colón',
  CONSTITUCION: 'Constitución',
  CORDOBA: 'Córdoba',
  DEAN: 'Deán',
  DIAZ: 'Díaz',
  'ENTRE RIOS': 'Entre Ríos',
  GASCON: 'Gascón',
  GOMEZ: 'Gómez',
  GUEMES: 'Güemes',
  HIPOLITO: 'Hipólito',
  JOSE: 'José',
  JUAREZ: 'Juárez',
  LOPEZ: 'López',
  MAIPU: 'Maipú',
  MARIA: 'María',
  MARMOL: 'Mármol',
  MARTIN: 'Martín',
  MELIAN: 'Melián',
  MEXICO: 'México',
  MUNIZ: 'Muñiz',
  NICOLAS: 'Nicolás',
  OLAZABAL: 'Olazábal',
  PARANA: 'Paraná',
  PENA: 'Peña',
  PERON: 'Perón',
  PERU: 'Perú',
  POTOSI: 'Potosí',
  PUEYRREDON: 'Pueyrredón',
  RAMON: 'Ramón',
  RAUL: 'Raúl',
  RODRIGUEZ: 'Rodríguez',
  SAENZ: 'Sáenz',
  'SAENZ PENA': 'Sáenz Peña',
  'SAN MARTIN': 'San Martín',
  'SAN NICOLAS': 'San Nicolás',
  SANCHEZ: 'Sánchez',
  'SANTA FE': 'Santa Fe',
  SARANDI: 'Sarandí',
  SOLIS: 'Solís',
  SUPERI: 'Superí',
  TACUARI: 'Tacuarí',
  TUCUMAN: 'Tucumán',
  VELEZ: 'Vélez',
  YAPEYU: 'Yapeyú',
}).map(([k, v]) => [new RegExp(`\\b${k}\\b`, 'gi'), v] as const);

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
