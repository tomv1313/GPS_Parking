/**
 * Offline RFC 5545 (.ics) calendar reminder generator for parked vehicle alarms.
 * Works natively on iOS Calendar, Google Calendar (Android), macOS, and Windows even when the PWA is closed.
 */

export interface ParkingReminderIcsInput {
  street: string;
  altura: string;
  barrio?: string;
  targetMs: number;
  leadMin: number;
  isMetered: boolean;
  blinkayAddress?: string;
  eventKind?: 'rule_change' | 'stay_end' | 'custom_time';
  lang?: 'es' | 'en' | 'pt';
}

function formatIcsUtc(epochMs: number): string {
  const d = new Date(epochMs);
  const y = d.getUTCFullYear();
  const mo = String(d.getUTCMonth() + 1).padStart(2, '0');
  const da = String(d.getUTCDate()).padStart(2, '0');
  const h = String(d.getUTCHours()).padStart(2, '0');
  const mi = String(d.getUTCMinutes()).padStart(2, '0');
  const s = String(d.getUTCSeconds()).padStart(2, '0');
  return `${y}${mo}${da}T${h}${mi}${s}Z`;
}

function escapeIcsText(raw: string): string {
  return raw
    .replace(/\\/g, '\\\\')
    .replace(/\r?\n/g, '\\n')
    .replace(/,/g, '\\,')
    .replace(/;/g, '\\;');
}

const ART_OFFSET_MS = -3 * 60 * 60 * 1000;
const DOW_SHORT_BY_LANG = {
  es: ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'],
  en: ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
  pt: ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'],
} as const;

function formatArtLabel(epochMs: number, lang: 'es' | 'en' | 'pt' = 'es'): string {
  const s = new Date(epochMs + ART_OFFSET_MS);
  const dows = DOW_SHORT_BY_LANG[lang] || DOW_SHORT_BY_LANG.es;
  const dow = dows[s.getUTCDay()];
  const dd = s.getUTCDate();
  const mo = String(s.getUTCMonth() + 1).padStart(2, '0');
  const hh = String(s.getUTCHours()).padStart(2, '0');
  const mm = String(s.getUTCMinutes()).padStart(2, '0');
  return `${dow} ${dd}/${mo} ${hh}:${mm}`;
}

type IcsLang = 'es' | 'en' | 'pt';

function normalizeIcsLang(raw?: string): IcsLang {
  switch (raw) {
    case 'en':
      return 'en';
    case 'pt':
      return 'pt';
    default:
      return 'es';
  }
}

function pickLang<T>(lang: IcsLang, map: Record<IcsLang, T>): T {
  return map[lang];
}

export function buildParkingReminderIcs(input: ParkingReminderIcsInput): string {
  const lang = normalizeIcsLang(input.lang);
  const kind = input.eventKind || 'rule_change';
  const safeLead =
    kind === 'custom_time'
      ? 0
      : Math.max(5, Math.min(720, Math.round(input.leadMin || 30)));
  const startUtc = formatIcsUtc(input.targetMs);
  const endUtc = formatIcsUtc(input.targetMs + 15 * 60_000);
  const stampUtc = formatIcsUtc(Date.now());
  const targetArt = formatArtLabel(input.targetMs, lang);
  const alarmArt = formatArtLabel(input.targetMs - safeLead * 60_000, lang);
  const place = `${input.street} ${input.altura}`.trim();
  const location = input.barrio ? `${place}, ${input.barrio}, CABA` : `${place}, CABA`;

  const summary = pickLang(lang, {
    en:
      kind === 'custom_time'
        ? `Parking alarm (${targetArt}): ${place}`
        : kind === 'stay_end'
          ? `Pick up car (${targetArt}): ${place}`
          : input.isMetered
            ? `Activate Blinkay (${targetArt}): ${place}`
            : `Move car (${targetArt}): ${place}`,
    pt:
      kind === 'custom_time'
        ? `Alarme de estacionamento (${targetArt}): ${place}`
        : kind === 'stay_end'
          ? `Retirar carro (${targetArt}): ${place}`
          : input.isMetered
            ? `Ativar Blinkay (${targetArt}): ${place}`
            : `Mover carro (${targetArt}): ${place}`,
    es:
      kind === 'custom_time'
        ? `Alarma estacionamiento (${targetArt}): ${place}`
        : kind === 'stay_end'
          ? `Retirar auto (${targetArt}): ${place}`
          : input.isMetered
            ? `Activar Blinkay (${targetArt}): ${place}`
            : `Mover auto (${targetArt}): ${place}`,
  });

  const descLines = pickLang(lang, {
    en: [
      kind === 'custom_time'
        ? `Fixed parking alarm scheduled for ${targetArt} ART at ${location}.`
        : kind === 'stay_end'
          ? `Planned stay ends on ${targetArt} ART at ${location}.`
          : input.isMetered
            ? `Metered parking (Blinkay) starts on ${targetArt} ART at ${location}.`
            : `Free parking window ends and NO PARKING starts on ${targetArt} ART at ${location}.`,
      safeLead > 0
        ? `Reminder set: ${safeLead} min before (${alarmArt} ART).`
        : `Reminder at exact time (${targetArt} ART).`,
    ],
    pt: [
      kind === 'custom_time'
        ? `Alarme fixo de estacionamento agendado para ${targetArt} ART em ${location}.`
        : kind === 'stay_end'
          ? `Fim da estadia prevista em ${targetArt} ART em ${location}.`
          : input.isMetered
            ? `O estacionamento rotativo (Blinkay) começa em ${targetArt} ART em ${location}.`
            : `A janela gratuita termina e passa a PROIBIDO ESTACIONAR em ${targetArt} ART em ${location}.`,
      safeLead > 0
        ? `Aviso configurado: ${safeLead} min antes (${alarmArt} ART).`
        : `Aviso na hora exata (${targetArt} ART).`,
    ],
    es: [
      kind === 'custom_time'
        ? `Alarma fija de estacionamiento programada para el ${targetArt} ART en ${location}.`
        : kind === 'stay_end'
          ? `Fin de estadía prevista el ${targetArt} ART en ${location}.`
          : input.isMetered
            ? `Arranca el horario medido (Blinkay) el ${targetArt} ART en ${location}.`
            : `Finaliza la ventana libre y pasa a PROHIBIDO ESTACIONAR el ${targetArt} ART en ${location}.`,
      safeLead > 0
        ? `Aviso configurado: ${safeLead} min antes (${alarmArt} ART).`
        : `Aviso a la hora exacta (${targetArt} ART).`,
    ],
  });

  if (input.isMetered && input.blinkayAddress) {
    descLines.push(
      pickLang(lang, {
        en: `Suggested Blinkay address: ${input.blinkayAddress}`,
        pt: `Endereço sugerido para o Blinkay: ${input.blinkayAddress}`,
        es: `Dirección sugerida para Blinkay: ${input.blinkayAddress}`,
      }),
    );
    descLines.push('Blinkay Web: https://webapp.blinkay.app/');
  }
  descLines.push(
    pickLang(lang, {
      en: 'Generated by Baquía Parking · CABA (official ART time).',
      pt: 'Gerado por Baquía Estacionar · CABA (horário oficial ART).',
      es: 'Generado por Baquía Estacionar · CABA (hora oficial ART).',
    }),
  );

  const alarmTag = pickLang(lang, {
    en: `${summary} (alert ${alarmArt} ART)`,
    pt: `${summary} (aviso ${alarmArt} ART)`,
    es: `${summary} (aviso ${alarmArt} ART)`,
  });

  const uid = `baquia-${Math.round(input.targetMs)}-${safeLead}@baquia-estacionar.local`;
  const prodLang = lang.toUpperCase();

  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    `PRODID:-//Baquia Estacionar//CABA Parking//${prodLang}`,
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    `UID:${uid}`,
    `DTSTAMP:${stampUtc}`,
    `DTSTART:${startUtc}`,
    `DTEND:${endUtc}`,
    `SUMMARY:${escapeIcsText(summary)}`,
    `LOCATION:${escapeIcsText(location)}`,
    `DESCRIPTION:${escapeIcsText(descLines.join('\n'))}`,
    'BEGIN:VALARM',
    'ACTION:DISPLAY',
    `TRIGGER:-PT${safeLead}M`,
    `DESCRIPTION:${escapeIcsText(alarmTag)}`,
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
    '',
  ].join('\r\n');
}

export function downloadParkingReminderIcs(input: ParkingReminderIcsInput): void {
  const lang = normalizeIcsLang(input.lang);
  const ics = buildParkingReminderIcs(input);
  const blob = new Blob([ics], { type: 'text/calendar;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = pickLang(lang, {
    en: 'parking-reminder-caba.ics',
    pt: 'lembrete-estacionamento-caba.ics',
    es: 'recordatorio-estacionamiento-caba.ics',
  });
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  window.setTimeout(() => URL.revokeObjectURL(url), 1000);
}
