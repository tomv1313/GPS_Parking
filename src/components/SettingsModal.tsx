import { useRef, useState, type ChangeEvent } from 'react';
import {
  Accessibility,
  Compass,
  Download,
  HelpCircle,
  Maximize2,
  Minimize2,
  RotateCcw,
  Sliders,
  Upload,
  WifiOff,
  X,
} from 'lucide-react';
import {
  ALL_LAYER_CHIP_KEYS,
  LAYER_CHIP_LABELS,
  type LayerChipKey,
} from '../types/parking';
import {
  exportPreferencesJson,
  parseImportedPreferencesJson,
  type NearbyAnchorMode,
  type StoredPreferences,
  type UiScale,
} from '../core/preferences';
import { LayerSwatch } from './LayerSwatch';

export interface ParkingSettingsState {
  nearbyEnabled: boolean;
  nearbyRadiusMeters: number;
  nearbyAnchor: NearbyAnchorMode;
  visibleLayerChips: LayerChipKey[];
  uiScale: UiScale;
  highContrast: boolean;
  colorblindFriendly: boolean;
  highlightSelectedElement: boolean;
  reducedMotion: boolean;
  hapticAlerts: boolean;
  soundAlerts: boolean;
  offlineMode: boolean;
}

interface SettingsModalProps {
  settings: ParkingSettingsState;
  hasGps: boolean;
  hasSearchAnchor: boolean;
  isFullscreen: boolean;
  onChange: (patch: Partial<ParkingSettingsState>) => void;
  onImportAll: (prefs: StoredPreferences) => void;
  onToggleFullscreen: () => void;
  onNotify: (title: string, body: string, tone?: 'info' | 'warn' | 'danger' | 'ok') => void;
  onClose: () => void;
}

type SettingsTab = 'radius' | 'interface' | 'offline';

const RADIUS_PRESETS = [200, 400, 600, 1000, 1500, 2000];

export function SettingsModal({
  settings,
  hasGps,
  hasSearchAnchor,
  isFullscreen,
  onChange,
  onImportAll,
  onToggleFullscreen,
  onNotify,
  onClose,
}: SettingsModalProps) {
  const [tab, setTab] = useState<SettingsTab>('radius');
  const importInputRef = useRef<HTMLInputElement | null>(null);

  const toggleChipVisible = (k: LayerChipKey) => {
    const exists = settings.visibleLayerChips.includes(k);
    const next = exists
      ? settings.visibleLayerChips.filter((x) => x !== k)
      : ALL_LAYER_CHIP_KEYS.filter((x) => x === k || settings.visibleLayerChips.includes(x));
    onChange({ visibleLayerChips: next });
  };

  const handleExport = () => {
    const json = exportPreferencesJson(settings);
    const blob = new Blob([json], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'baquia-estacionar-config.json';
    a.click();
    URL.revokeObjectURL(url);
    onNotify('Configuración exportada', 'Se descargó baquia-estacionar-config.json.', 'ok');
  };

  const handleImport = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    try {
      const parsed = parseImportedPreferencesJson(await file.text());
      onImportAll(parsed);
      onNotify('Configuración importada', 'Tus preferencias se aplicaron correctamente.', 'ok');
    } catch (err) {
      onNotify(
        'Error al importar',
        err instanceof Error ? err.message : 'Archivo JSON inválido.',
        'danger',
      );
    } finally {
      if (importInputRef.current) importInputRef.current.value = '';
    }
  };

  const fmtRadius = (m: number) => (m >= 1000 ? `${(m / 1000).toFixed(m % 1000 === 0 ? 0 : 1)} km` : `${m} m`);

  return (
    <div
      className="modal-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label="Ajustes de Baquía Estacionar"
      onClick={onClose}
    >
      <div className="modal-card modal-card-wide" onClick={(e) => e.stopPropagation()}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Sliders size={16} color="var(--accent)" />
            <div>
              <strong style={{ fontSize: 15 }}>Ajustes · Baquía Estacionar</strong>
              <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                Guardado localmente en este dispositivo (sin consumo de nube)
              </div>
            </div>
          </div>
          <button type="button" className="btn chip" onClick={onClose} aria-label="Cerrar ajustes">
            <X size={14} />
          </button>
        </div>

        <div className="settings-tabs" role="tablist">
          {(
            [
              ['radius', 'Radio y Mapa'],
              ['interface', 'Interfaz y Accesib.'],
              ['offline', 'Offline y Guía'],
            ] as Array<[SettingsTab, string]>
          ).map(([id, label]) => (
            <button
              key={id}
              type="button"
              role="tab"
              aria-selected={tab === id}
              className={`settings-tab-btn ${tab === id ? 'active' : ''}`}
              onClick={() => setTab(id)}
            >
              {label}
            </button>
          ))}
        </div>

        {tab === 'radius' && (
          <>
            <div className="settings-section">
              <strong style={{ fontSize: 13, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                <Compass size={14} color="#0ea5e9" />
                Mostrar solo dentro de una distancia
              </strong>
              <div className="choice-grid cols-2">
                <button
                  type="button"
                  className={`choice-card ${!settings.nearbyEnabled ? 'selected' : ''}`}
                  aria-pressed={!settings.nearbyEnabled}
                  onClick={() => onChange({ nearbyEnabled: false })}
                >
                  <strong>Todo CABA</strong>
                  <span>Sin límite de distancia</span>
                </button>
                <button
                  type="button"
                  className={`choice-card ${settings.nearbyEnabled ? 'selected' : ''}`}
                  aria-pressed={settings.nearbyEnabled}
                  onClick={() => onChange({ nearbyEnabled: true })}
                >
                  <strong>Solo cercanos</strong>
                  <span>Hasta {fmtRadius(settings.nearbyRadiusMeters)}</span>
                </button>
              </div>

              {settings.nearbyEnabled && (
                <>
                  <div>
                    <label className="field-label" htmlFor="parking-radius-slider">
                      Radio visible: <strong>{fmtRadius(settings.nearbyRadiusMeters)}</strong>
                    </label>
                    <input
                      id="parking-radius-slider"
                      type="range"
                      min={100}
                      max={3000}
                      step={50}
                      style={{ width: '100%', accentColor: 'var(--accent)' }}
                      value={settings.nearbyRadiusMeters}
                      onChange={(e) => onChange({ nearbyRadiusMeters: Number(e.target.value) })}
                    />
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4, marginTop: 4 }}>
                      {RADIUS_PRESETS.map((m) => (
                        <button
                          key={m}
                          type="button"
                          className={`btn chip ${settings.nearbyRadiusMeters === m ? 'primary' : ''}`}
                          onClick={() => onChange({ nearbyRadiusMeters: m })}
                        >
                          {fmtRadius(m)}
                        </button>
                      ))}
                    </div>
                  </div>

                  <div>
                    <span className="field-label">Punto de referencia del radio</span>
                    <div className="choice-grid cols-2">
                      {(
                        [
                          ['auto', 'Automático', 'Destino → GPS → Centro'],
                          ['gps', 'Mi GPS', hasGps ? 'GPS activo' : 'Esperando GPS'],
                          ['search', 'Destino buscado', hasSearchAnchor ? 'Dirección fijada' : 'Buscá una calle'],
                          ['center', 'Centro del mapa', 'Se mueve al desplazar'],
                        ] as Array<[NearbyAnchorMode, string, string]>
                      ).map(([mode, title, sub]) => (
                        <button
                          key={mode}
                          type="button"
                          className={`choice-card ${settings.nearbyAnchor === mode ? 'selected' : ''}`}
                          aria-pressed={settings.nearbyAnchor === mode}
                          onClick={() => onChange({ nearbyAnchor: mode })}
                        >
                          <strong>{title}</strong>
                          <span>{sub}</span>
                        </button>
                      ))}
                    </div>
                  </div>
                </>
              )}
              <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                Filtra localmente en tu dispositivo las veredas, paradas, garajes, cajones, carteles y reportes fuera del radio elegido y dibuja un anillo celeste de referencia.
              </div>
            </div>

            <div className="settings-section">
              <strong style={{ fontSize: 13 }}>Alertas de recordatorio</strong>
              <label className="toggle-row">
                <div>
                  <strong>Sonido de aviso (Web Audio)</strong>
                  <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                    Emite un tono breve cuando dispara el recordatorio de cambio de horario
                  </div>
                </div>
                <input
                  type="checkbox"
                  checked={settings.soundAlerts}
                  onChange={(e) => onChange({ soundAlerts: e.target.checked })}
                />
              </label>
              <label className="toggle-row">
                <div>
                  <strong>Vibración háptica</strong>
                  <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                    Pulso de vibración al sonar un aviso en celulares compatibles
                  </div>
                </div>
                <input
                  type="checkbox"
                  checked={settings.hapticAlerts}
                  onChange={(e) => onChange({ hapticAlerts: e.target.checked })}
                />
              </label>
            </div>
          </>
        )}

        {tab === 'interface' && (
          <>
            <div className="settings-section">
              <strong style={{ fontSize: 13, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                <Accessibility size={14} color="var(--accent)" />
                Accesibilidad y lectura en calle
              </strong>
              <div>
                <span className="field-label">Tamaño de texto y botones</span>
                <div className="choice-grid">
                  {(
                    [
                      ['normal', 'Normal', '100 %'],
                      ['large', 'Grande', '112 %'],
                      ['xlarge', 'Muy grande', '124 %'],
                    ] as Array<[UiScale, string, string]>
                  ).map(([scale, title, sub]) => (
                    <button
                      key={scale}
                      type="button"
                      className={`choice-card ${settings.uiScale === scale ? 'selected' : ''}`}
                      aria-pressed={settings.uiScale === scale}
                      onClick={() => onChange({ uiScale: scale })}
                    >
                      <strong>{title}</strong>
                      <span>{sub}</span>
                    </button>
                  ))}
                </div>
              </div>

              <label className="toggle-row">
                <div>
                  <strong>Alto contraste (WCAG AAA)</strong>
                  <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                    Bordes reforzados y contraste máximo al rayo del sol
                  </div>
                </div>
                <input
                  type="checkbox"
                  checked={settings.highContrast}
                  onChange={(e) => onChange({ highContrast: e.target.checked })}
                />
              </label>

              <label className="toggle-row">
                <div>
                  <strong>Paleta apta daltonismo (Okabe-Ito)</strong>
                  <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                    Reemplaza verde/rojo por azul/bermellón en las veredas para evitar confusiones
                  </div>
                </div>
                <input
                  type="checkbox"
                  checked={settings.colorblindFriendly}
                  onChange={(e) => onChange({ colorblindFriendly: e.target.checked })}
                />
              </label>

              <label className="toggle-row">
                <div>
                  <strong>Resaltar elemento seleccionado en el mapa</strong>
                  <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                    Dibuja un reborde oscuro (tema claro) o blanco (tema oscuro) alrededor del elemento mostrado en la ficha
                  </div>
                </div>
                <input
                  type="checkbox"
                  checked={settings.highlightSelectedElement}
                  onChange={(e) => onChange({ highlightSelectedElement: e.target.checked })}
                />
              </label>

              <label className="toggle-row">
                <div>
                  <strong>Reducir animaciones</strong>
                  <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                    Desactiva transiciones y vuelos animados de cámara
                  </div>
                </div>
                <input
                  type="checkbox"
                  checked={settings.reducedMotion}
                  onChange={(e) => onChange({ reducedMotion: e.target.checked })}
                />
              </label>
            </div>

            <div className="settings-section">
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 6 }}>
                <strong style={{ fontSize: 13 }}>
                  Chips visibles en el mapa ({settings.visibleLayerChips.length}/{ALL_LAYER_CHIP_KEYS.length})
                </strong>
                <button
                  type="button"
                  className="btn chip"
                  onClick={() => onChange({ visibleLayerChips: [...ALL_LAYER_CHIP_KEYS] })}
                >
                  <RotateCcw size={11} /> Todos
                </button>
              </div>
              <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                Ocultá chips que no usás para despejar la barra móvil (no apaga la capa si estaba activa).
              </div>
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 4 }}>
                {ALL_LAYER_CHIP_KEYS.map((k) => (
                  <label key={k} className="toggle-row" style={{ padding: '3px 4px' }}>
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                      <LayerSwatch chip={k} colorblindFriendly={settings.colorblindFriendly} />
                      {LAYER_CHIP_LABELS[k]}
                    </span>
                    <input
                      type="checkbox"
                      checked={settings.visibleLayerChips.includes(k)}
                      onChange={() => toggleChipVisible(k)}
                    />
                  </label>
                ))}
              </div>
            </div>
          </>
        )}

        {tab === 'offline' && (
          <>
            <div className="settings-section">
              <label className="toggle-row">
                <div>
                  <strong style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                    <WifiOff size={14} color={settings.offlineMode ? '#f59e0b' : 'var(--accent)'} />
                    Modo sin conexión
                  </strong>
                  <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                    Pausa búsquedas online (Nominatim), sincronización de reloj y comunidad; usa solo el mapa vectorial cacheado y los barrios locales.
                  </div>
                </div>
                <input
                  type="checkbox"
                  checked={settings.offlineMode}
                  onChange={(e) => onChange({ offlineMode: e.target.checked })}
                />
              </label>

              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                <button type="button" className="btn chip" onClick={onToggleFullscreen}>
                  {isFullscreen ? <Minimize2 size={12} /> : <Maximize2 size={12} />}
                  {isFullscreen ? 'Salir pantalla completa' : 'Pantalla completa'}
                </button>
                <button type="button" className="btn chip" onClick={handleExport}>
                  <Download size={12} /> Exportar JSON
                </button>
                <button
                  type="button"
                  className="btn chip"
                  onClick={() => importInputRef.current?.click()}
                >
                  <Upload size={12} /> Importar JSON
                </button>
                <input
                  ref={importInputRef}
                  type="file"
                  accept="application/json,.json"
                  style={{ display: 'none' }}
                  onChange={handleImport}
                />
              </div>
            </div>

            <div className="settings-section" style={{ fontSize: 11.5, lineHeight: 1.45 }}>
              <strong style={{ fontSize: 13, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                <HelpCircle size={14} color="var(--accent)" />
                Guía rápida de capas y fuentes
              </strong>
              <div>
                <strong>Entornos (E / + / ! / X / S / $ / D):</strong> muestra establecimientos educativos (±10 m en horario escolar y aviso de posible dársena <em>Sube y Baja</em>, con halo amarillo si Mapillary detectó cartel), centros de salud (±10 m 24 h), comisarías/bomberos (24 h sin cartel ni detención), pasos ferroviarios a nivel (±50 m a cada lado), bocas de Subte (24 h sin cartel), bancos (Lun–Vie 10–15 h) y embajadas/consulados.
              </div>
              <div>
                <strong>Centro / Peatonal:</strong> delimita el <strong>Área Ambiental Buenos Aires Centro</strong> (Ley 5.786, Lun–Vie hábiles 11–16 h; el GCBA mantiene actualmente la libre circulación sin trámite REBAC vigente), calles de convivencia/peatonales (24 h sin cartel), carriles exclusivos y puentes/túneles.
              </div>
              <div>
                <strong>Residentes registrados (CABA):</strong> en la Ciudad no existen cuadras públicas exclusivas para residentes (solo reservas domiciliarias individuales por discapacidad, Cap. 7.3). En la zona tarifada, los residentes empadronados vía MiBA estacionan <strong>gratis en un radio de 300 m</strong> de su domicilio, sin reservar lugar fijo (no residentes pueden estacionar pagando por Blinkay).
              </div>
              <div>
                <strong>Ferias / Decks (F / G / B):</strong> 184 <strong>Ferias barriales FIAB</strong> resaltadas en rojo/naranja cuando coinciden con tu día o estadía, decks gastronómicos con permiso GCBA otorgado y estaciones Ecobici sobre calzada.
              </div>
              <div>
                <strong>Carteles calle (antes &ldquo;Carteles IA&rdquo;):</strong> señales reales detectadas en fotos callejeras de <strong>Mapillary (CC BY-SA 4.0)</strong> desde 2023. Si aparecen en una cuadra que el GCBA marca libre, verás el borde naranja punteado (<em>⚠ Solo alertas</em>).
              </div>
              <div>
                <strong>Paradas de colectivo (±10 m):</strong> el padrón oficial del GCBA es del <strong>08/08/2019</strong>; cada parada indica si fue corroborada con Mapillary y/o OpenStreetMap posteriores.
              </div>
              <div>
                <strong>Recordatorio legal (no mapeable metro a metro):</strong> siempre verificá en el lugar ochavas, sendas peatonales, rampas de discapacidad, garajes particulares (+1 m a cada lado en calles angostas), reservas domiciliarias de discapacidad, contenedores de residuos y obras temporales.
              </div>
            </div>
          </>
        )}
      </div>
    </div>
  );
}

export default SettingsModal;
