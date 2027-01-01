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
const DOW_SHORT = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];

function formatArtLabel(epochMs: number): string {
  const s = new Date(epochMs + ART_OFFSET_MS);
  const dow = DOW_SHORT[s.getUTCDay()];
  const dd = s.getUTCDate();
  const mo = String(s.getUTCMonth() + 1).padStart(2, '0');
  const hh = String(s.getUTCHours()).padStart(2, '0');
  const mm = String(s.getUTCMinutes()).padStart(2, '0');
  return `${dow} ${dd}/${mo} ${hh}:${mm}`;
}

export function buildParkingReminderIcs(input: ParkingReminderIcsInput): string {
  const kind = input.eventKind || 'rule_change';
  const safeLead =
    kind === 'custom_time'
      ? 0
      : Math.max(5, Math.min(720, Math.round(input.leadMin || 30)));
  const startUtc = formatIcsUtc(input.targetMs);
  const endUtc = formatIcsUtc(input.targetMs + 15 * 60_000);
  const stampUtc = formatIcsUtc(Date.now());
  const targetArt = formatArtLabel(input.targetMs);
  const alarmArt = formatArtLabel(input.targetMs - safeLead * 60_000);
  const place = `${input.street} ${input.altura}`.trim();
  const location = input.barrio ? `${place}, ${input.barrio}, CABA` : `${place}, CABA`;

  const summary =
    kind === 'custom_time'
      ? `Alarma estacionamiento (${targetArt}): ${place}`
      : kind === 'stay_end'
        ? `Retirar auto (${targetArt}): ${place}`
        : input.isMetered
          ? `Activar Blinkay (${targetArt}): ${place}`
          : `Mover auto (${targetArt}): ${place}`;

  const descLines = [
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
  ];
  if (input.isMetered && input.blinkayAddress) {
    descLines.push(`Dirección sugerida para Blinkay: ${input.blinkayAddress}`);
    descLines.push('Blinkay Web: https://webapp.blinkay.app/');
  }
  descLines.push('Generado por Baquía Estacionar · CABA (hora oficial ART).');

  const uid = `baquia-${Math.round(input.targetMs)}-${safeLead}@baquia-estacionar.local`;

  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Baquia Estacionar//CABA Parking//ES',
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
    `DESCRIPTION:${escapeIcsText(`${summary} (aviso ${alarmArt} ART)`)}`,
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
    '',
  ].join('\r\n');
}

export function downloadParkingReminderIcs(input: ParkingReminderIcsInput): void {
  const ics = buildParkingReminderIcs(input);
  const blob = new Blob([ics], { type: 'text/calendar;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = 'recordatorio-estacionamiento-caba.ics';
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  window.setTimeout(() => URL.revokeObjectURL(url), 1000);
}
