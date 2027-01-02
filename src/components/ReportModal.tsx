import { useState } from 'react';
import { X } from 'lucide-react';
import {
  formatCoordinates,
  localizeReportCategory,
  localizeReportSchedule,
  t,
  type AppLang,
  type CoordinateFormat,
} from '../core/i18n';
import { CATEGORY_LABELS, type SignReportCategory, type SignReportSchedule } from '../types/parking';

export { CATEGORY_LABELS };

interface ReportModalProps {
  initial: {
    lat: number;
    lng: number;
    street: string;
    altura: string;
    lado: 'I' | 'D' | '';
    barrio: string;
  };
  submitting: boolean;
  onClose: () => void;
  onSubmit: (payload: {
    lat: number;
    lng: number;
    street: string;
    altura: string;
    lado: 'I' | 'D' | '';
    barrio: string;
    category: SignReportCategory;
    schedule: SignReportSchedule;
    note: string;
  }) => Promise<void>;
  lang?: AppLang;
  coordinateFormat?: CoordinateFormat;
}

const REPORT_SCHEDULES: readonly SignReportSchedule[] = [
  '24h',
  'weekdays_7_21',
  'weekdays_8_20',
  'weekdays_7_19',
  'metered',
  'other',
];

export function ReportModal({
  initial,
  submitting,
  onClose,
  onSubmit,
  lang = 'es',
  coordinateFormat = 'decimal',
}: ReportModalProps) {
  const [street, setStreet] = useState(initial.street);
  const [altura, setAltura] = useState(initial.altura);
  const [lado, setLado] = useState<'I' | 'D' | ''>(initial.lado);
  const [barrio, setBarrio] = useState(initial.barrio);
  const [category, setCategory] = useState<SignReportCategory>('no_parking');
  const [schedule, setSchedule] = useState<SignReportSchedule>('24h');
  const [note, setNote] = useState('');
  const [err, setErr] = useState('');

  async function handleForm(e: React.FormEvent) {
    e.preventDefault();
    if (!street.trim()) {
      setErr(`${t(lang, 'reportStreetLabel')} *`);
      return;
    }
    setErr('');
    await onSubmit({
      lat: initial.lat,
      lng: initial.lng,
      street: street.trim(),
      altura: altura.trim(),
      lado,
      barrio: barrio.trim(),
      category,
      schedule,
      note: note.trim(),
    });
  }

  return (
    <div
      className="modal-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label={t(lang, 'reportSheetTitle')}
    >
      <div className="modal-card">
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
          <div>
            <strong style={{ fontSize: 15 }}>{t(lang, 'reportSheetTitle')}</strong>
            <div style={{ fontSize: 11, color: 'var(--muted)' }}>
              {t(lang, 'reportSheetSubtitle')} · {formatCoordinates(initial.lat, initial.lng, coordinateFormat)}
            </div>
          </div>
          <button className="btn chip" type="button" onClick={onClose} aria-label={t(lang, 'close')}>
            <X size={14} />
          </button>
        </div>

        <form onSubmit={handleForm} style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div>
            <label htmlFor="report-category" className="field-label">{t(lang, 'reportCategoryLabel')}</label>
            <select
              id="report-category"
              aria-label={t(lang, 'reportCategoryLabel')}
              className="select"
              style={{ width: '100%' }}
              value={category}
              onChange={(e) => setCategory(e.target.value as SignReportCategory)}
            >
              {(Object.keys(CATEGORY_LABELS) as SignReportCategory[]).map((k) => (
                <option key={k} value={k}>
                  {localizeReportCategory(k, lang)}
                </option>
              ))}
            </select>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: '1fr 110px', gap: 8 }}>
            <div>
              <label htmlFor="report-street" className="field-label">{t(lang, 'reportStreetLabel')}</label>
              <input
                id="report-street"
                aria-label={t(lang, 'reportStreetLabel')}
                className="input"
                style={{ width: '100%' }}
                maxLength={120}
                value={street}
                onChange={(e) => setStreet(e.target.value)}
                placeholder="Ej: Agüero"
              />
            </div>
            <div>
              <label htmlFor="report-altura" className="field-label">{t(lang, 'reportAlturaLabel')}</label>
              <input
                id="report-altura"
                aria-label={t(lang, 'reportAlturaLabel')}
                className="input"
                style={{ width: '100%' }}
                maxLength={40}
                value={altura}
                onChange={(e) => setAltura(e.target.value)}
                placeholder="1600"
              />
            </div>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 8 }}>
            <div>
              <label htmlFor="report-side" className="field-label">{t(lang, 'reportSideLabel')}</label>
              <select
                id="report-side"
                aria-label={t(lang, 'reportSideLabel')}
                className="select"
                style={{ width: '100%' }}
                value={lado}
                onChange={(e) => setLado(e.target.value as 'I' | 'D' | '')}
              >
                <option value="">{t(lang, 'reportSideAny')}</option>
                <option value="I">{t(lang, 'reportSideLeft')}</option>
                <option value="D">{t(lang, 'reportSideRight')}</option>
              </select>
            </div>
            <div>
              <label htmlFor="report-schedule" className="field-label">{t(lang, 'reportScheduleLabel')}</label>
              <select
                id="report-schedule"
                aria-label={t(lang, 'reportScheduleLabel')}
                className="select"
                style={{ width: '100%' }}
                value={schedule}
                onChange={(e) => setSchedule(e.target.value as SignReportSchedule)}
              >
                {REPORT_SCHEDULES.map((s) => (
                  <option key={s} value={s}>
                    {localizeReportSchedule(s, lang)}
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label htmlFor="report-barrio" className="field-label">{t(lang, 'reportBarrioLabel')}</label>
              <input
                id="report-barrio"
                aria-label={t(lang, 'reportBarrioLabel')}
                className="input"
                style={{ width: '100%' }}
                maxLength={60}
                value={barrio}
                onChange={(e) => setBarrio(e.target.value)}
                placeholder="Palermo"
              />
            </div>
          </div>

          <div>
            <label htmlFor="report-note" className="field-label">{t(lang, 'reportNoteLabel')}</label>
            <textarea
              id="report-note"
              aria-label={t(lang, 'reportNoteLabel')}
              className="input"
              style={{ width: '100%', minHeight: 64, resize: 'vertical', fontFamily: 'inherit' }}
              maxLength={280}
              value={note}
              onChange={(e) => setNote(e.target.value)}
              placeholder={t(lang, 'parkHereNoteHint')}
            />
          </div>

          {err && <div style={{ color: '#ef4444', fontSize: 12 }}>{err}</div>}

          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 4 }}>
            <button type="button" className="btn" onClick={onClose} disabled={submitting}>
              {t(lang, 'cancel')}
            </button>
            <button type="submit" className="btn primary" disabled={submitting}>
              {submitting ? t(lang, 'loading') : t(lang, 'reportSubmitBtn')}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}

export default ReportModal;
