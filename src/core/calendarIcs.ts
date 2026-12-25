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

export function buildParkingReminderIcs(input: ParkingReminderIcsInput): string {
  const safeLead = Math.max(5, Math.min(720, Math.round(input.leadMin || 30)));
  const startUtc = formatIcsUtc(input.targetMs);
  const endUtc = formatIcsUtc(input.targetMs + 15 * 60_000);
  const stampUtc = formatIcsUtc(Date.now());
  const place = `${input.street} ${input.altura}`.trim();
  const location = input.barrio ? `${place}, ${input.barrio}, CABA` : `${place}, CABA`;

  const summary = input.isMetered
    ? `Activar Blinkay: ${place}`
    : `Mover auto (pasa a prohibido): ${place}`;

  const descLines = [
    input.isMetered
      ? `Arranca el horario medido (Blinkay) en ${location}.`
      : `Finaliza la ventana libre y pasa a PROHIBIDO ESTACIONAR en ${location}.`,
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
    `DESCRIPTION:${escapeIcsText(summary)}`,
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
