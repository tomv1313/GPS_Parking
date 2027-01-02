import type { RuleCode } from '../types/parking.ts';
import type { VeredaEvaluation } from './parkingRules.ts';
import { type AppLang, localizeParkingText, t } from './i18n.ts';

export type ParkRestrictionSeverity = 'none' | 'caution' | 'prohibited';

export interface ParkRestrictionAssessment {
  severity: ParkRestrictionSeverity;
  reasons: string[];
}

export interface WebParkHereDraft {
  lat: number;
  lng: number;
  street: string;
  altura: string;
  lado: 'I' | 'D' | '';
  barrio: string;
  rule: RuleCode;
  tarifa: '' | 'simple' | 'progresiva';
  conv?: number;
  contextAlerts?: string[];
  hasBusStop?: boolean;
  hasCajon?: boolean;
  hasMapillaryConflict?: boolean;
}

export function evaluateWebParkHereRestrictions(
  draft: WebParkHereDraft,
  ev: VeredaEvaluation,
  lang: AppLang,
): ParkRestrictionAssessment {
  let severity: ParkRestrictionSeverity = 'none';
  const reasons: string[] = [];
  const elevate = (next: ParkRestrictionSeverity) => {
    const order: Record<ParkRestrictionSeverity, number> = { none: 0, caution: 1, prohibited: 2 };
    if (order[next] > order[severity]) severity = next;
  };
  const addReason = (txt: string) => {
    const clean = txt.trim();
    if (clean && !reasons.includes(clean)) reasons.push(clean);
  };

  if (ev.severity === 'danger' || (ev.severity === 'warn' && ev.regimeKind === 'ave_cross')) {
    elevate('prohibited');
    const h = localizeParkingText(ev.headline, lang);
    const d = localizeParkingText(ev.detail, lang);
    addReason(d ? `${h} — ${d}` : h);
  } else if (ev.severity === 'paid' || ev.severity === 'warn') {
    elevate('caution');
    const h = localizeParkingText(ev.headline, lang);
    const d = localizeParkingText(ev.detail, lang);
    addReason(d ? `${h} — ${d}` : h);
  }

  if (draft.hasMapillaryConflict) {
    elevate('prohibited');
    addReason(t(lang, 'parkRestrictionMapillaryConflict'));
  }
  if (draft.hasBusStop) {
    elevate('caution');
    addReason(t(lang, 'parkRestrictionBusStop'));
  }
  if (draft.hasCajon) {
    elevate('caution');
    addReason(t(lang, 'parkRestrictionCajon'));
  }
  for (const alert of draft.contextAlerts ?? []) {
    elevate('caution');
    addReason(localizeParkingText(alert, lang));
  }

  return { severity, reasons: reasons.slice(0, 4) };
}
