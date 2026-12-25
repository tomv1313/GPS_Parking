import { useState } from 'react';
import { X } from 'lucide-react';
import type { SignReportCategory, SignReportSchedule } from '../types/parking';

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
}

export const CATEGORY_LABELS: Record<SignReportCategory, string> = {
  no_parking: 'Cartel Prohibido Estacionar',
  no_stopping: 'Prohibido Estacionar y Detenerse',
  bus_bay: 'Parada de colectivo / cajón pintado',
  ciclovia: 'Ciclovía / bicisenda nueva',
  metered_change: 'Cambio en Estacionamiento Medido',
  garage_closed: 'Garage cerrado / cambio de acceso',
  allowed_change: 'Ahora permitido estacionar',
  other: 'Otra novedad en la cuadra',
};

export function ReportModal({ initial, submitting, onClose, onSubmit }: ReportModalProps) {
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
      setErr('Indicá al menos el nombre de la calle.');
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
    <div className="modal-backdrop" role="dialog" aria-modal="true" aria-label="Reportar cartel o cambio">
      <div className="modal-card">
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
          <div>
            <strong style={{ fontSize: 15 }}>Reportar cartel o novedad</strong>
            <div style={{ fontSize: 11, color: 'var(--muted)' }}>
              Visible para toda la comunidad · se solicita cuenta de Google al guardar
            </div>
          </div>
          <button className="btn chip" type="button" onClick={onClose} aria-label="Cerrar">
            <X size={14} />
          </button>
        </div>

        <form onSubmit={handleForm} style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div>
            <label className="field-label">Tipo de señal / novedad</label>
            <select
              className="select"
              style={{ width: '100%' }}
              value={category}
              onChange={(e) => setCategory(e.target.value as SignReportCategory)}
            >
              {(Object.keys(CATEGORY_LABELS) as SignReportCategory[]).map((k) => (
                <option key={k} value={k}>
                  {CATEGORY_LABELS[k]}
                </option>
              ))}
            </select>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: '1fr 110px', gap: 8 }}>
            <div>
              <label className="field-label">Calle</label>
              <input
                className="input"
                style={{ width: '100%' }}
                maxLength={120}
                value={street}
                onChange={(e) => setStreet(e.target.value)}
                placeholder="Ej: Agüero"
              />
            </div>
            <div>
              <label className="field-label">Altura</label>
              <input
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
              <label className="field-label">Mano / Vereda</label>
              <select
                className="select"
                style={{ width: '100%' }}
                value={lado}
                onChange={(e) => setLado(e.target.value as 'I' | 'D' | '')}
              >
                <option value="">Sin especificar</option>
                <option value="I">Izquierda</option>
                <option value="D">Derecha</option>
              </select>
            </div>
            <div>
              <label className="field-label">Horario</label>
              <select
                className="select"
                style={{ width: '100%' }}
                value={schedule}
                onChange={(e) => setSchedule(e.target.value as SignReportSchedule)}
              >
                <option value="24h">24 horas</option>
                <option value="weekdays_7_21">Hábiles 7–21 h</option>
                <option value="metered">Medido (8–20 / Sáb 8–13)</option>
                <option value="other">Otro horario</option>
              </select>
            </div>
            <div>
              <label className="field-label">Barrio</label>
              <input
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
            <label className="field-label">Detalle breve (opcional, máx. 280 caracteres)</label>
            <textarea
              className="input"
              style={{ width: '100%', minHeight: 64, resize: 'vertical', fontFamily: 'inherit' }}
              maxLength={280}
              value={note}
              onChange={(e) => setNote(e.target.value)}
              placeholder="Ej: Cartel nuevo en poste a mitad de cuadra, frente al 2542."
            />
          </div>

          {err && <div style={{ color: '#ef4444', fontSize: 12 }}>{err}</div>}

          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 4 }}>
            <button type="button" className="btn" onClick={onClose} disabled={submitting}>
              Cancelar
            </button>
            <button type="submit" className="btn primary" disabled={submitting}>
              {submitting ? 'Publicando...' : 'Publicar reporte'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
