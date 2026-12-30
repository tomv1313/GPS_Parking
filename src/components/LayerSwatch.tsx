import type { LayerChipKey } from '../types/parking';
import type { RegimeWindowResult } from '../core/parkingRules';

interface LayerSwatchProps {
  chip: LayerChipKey;
  colorblindFriendly?: boolean;
  onlyMapillaryAlerts?: boolean;
  aveWindow?: RegimeWindowResult;
  medWindow?: RegimeWindowResult;
  cajWindow?: RegimeWindowResult;
  centroWindow?: RegimeWindowResult;
}

/**
 * Compact inline visual legend swatch rendered directly inside each layer chip
 * (and Settings layer toggle) so users immediately recognize every layer's map
 * symbol without needing to open the full legend first.
 */
export function LayerSwatch({
  chip,
  colorblindFriendly = false,
  onlyMapillaryAlerts = false,
  aveWindow,
  medWindow,
  cajWindow,
  centroWindow,
}: LayerSwatchProps) {
  const free24 = colorblindFriendly ? '#0072b2' : '#10b981';
  const freeTemp = colorblindFriendly ? '#56b4e9' : '#84cc16';
  const prohib24 = colorblindFriendly ? '#d55e00' : '#ef4444';
  const aveCol = colorblindFriendly ? '#e69f00' : '#f59e0b';
  const midVeredaCol = medWindow?.nowActive
    ? '#3b82f6'
    : aveWindow?.nowActive
      ? aveCol
      : freeTemp;

  switch (chip) {
    case 'veredas':
      if (onlyMapillaryAlerts) {
        return <i className="chip-swatch dashed" style={{ color: '#f97316' }} aria-hidden="true" />;
      }
      return (
        <span className="chip-swatch-tri" aria-hidden="true">
          <i style={{ background: free24 }} />
          <i style={{ background: midVeredaCol }} />
          <i style={{ background: prohib24 }} />
        </span>
      );
    case 'busZones':
      return (
        <i
          className="chip-swatch"
          style={{ background: '#be123c', border: '1px solid #fde047', height: 5 }}
          aria-hidden="true"
        />
      );
    case 'garages':
      return (
        <i
          className="chip-swatch-badge"
          style={{ background: '#0284c7', borderColor: '#ffffff' }}
          aria-hidden="true"
        >
          P
        </i>
      );
    case 'cajones': {
      const cajCol = cajWindow
        ? cajWindow.nowActive
          ? '#4f46e5'
          : cajWindow.crossesIntoActive
            ? '#f97316'
            : freeTemp
        : '#4f46e5';
      return (
        <i
          className="chip-swatch dot"
          style={{ background: cajCol, border: '1.5px solid #ffffff' }}
          aria-hidden="true"
        />
      );
    }
    case 'entornos':
      return (
        <i
          className="chip-swatch-badge"
          style={{ background: '#d97706', borderColor: '#fde047' }}
          aria-hidden="true"
        >
          E
        </i>
      );
    case 'zonasRestringidas': {
      const zonaCol = centroWindow?.nowActive ? '#e11d48' : '#a855f7';
      return <i className="chip-swatch dashed" style={{ color: zonaCol }} aria-hidden="true" />;
    }
    case 'extrasUrbanos':
      return (
        <span className="chip-swatch-combo" aria-hidden="true">
          <i className="chip-swatch dashed feria" style={{ color: '#e11d48' }} />
          <i
            className="chip-swatch dot"
            style={{ background: '#b45309', border: '1.2px solid #ffffff' }}
          />
        </span>
      );
    case 'mapillary':
      return (
        <i
          className="chip-swatch dot"
          style={{ background: '#f97316', border: '1.5px solid #ffffff' }}
          aria-hidden="true"
        />
      );
    case 'ciclovias':
      return <i className="chip-swatch dashed" style={{ color: '#06b6d4' }} aria-hidden="true" />;
    case 'metrobus':
      return <i className="chip-swatch" style={{ background: '#f43f5e' }} aria-hidden="true" />;
    case 'community':
      return (
        <i
          className="chip-swatch dot"
          style={{ background: '#e11d48', border: '1.5px solid #fef08a' }}
          aria-hidden="true"
        />
      );
    case 'onlyMapillaryAlerts':
      return <i className="chip-swatch dashed" style={{ color: '#f97316' }} aria-hidden="true" />;
    case 'delitoAutomotor':
      return (
        <span className="chip-swatch-tri" aria-hidden="true">
          <i style={{ background: '#fbbf24' }} />
          <i style={{ background: '#f97316' }} />
          <i style={{ background: '#dc2626' }} />
        </span>
      );
    case 'riesgoHidrico':
      return (
        <i
          className="chip-swatch"
          style={{ background: 'rgba(14, 165, 233, 0.45)', border: '1.5px solid #0284c7', height: 8 }}
          aria-hidden="true"
        />
      );
    case 'cortesTransito':
      return <i className="chip-swatch dashed" style={{ color: '#dc2626' }} aria-hidden="true" />;
    case 'contenedores':
      return (
        <span className="chip-swatch-combo" aria-hidden="true">
          <i className="chip-swatch dot" style={{ background: '#64748b', border: '1.2px solid #ffffff' }} />
          <i className="chip-swatch dot" style={{ background: '#16a34a', border: '1.2px solid #ffffff' }} />
        </span>
      );
    case 'playasPublicas':
      return (
        <i
          className="chip-swatch-badge"
          style={{ background: '#0f766e', borderColor: '#ccfbf1' }}
          aria-hidden="true"
        >
          P
        </i>
      );
    case 'camarasControl':
      return (
        <i
          className="chip-swatch dot"
          style={{ background: '#c026d3', border: '1.5px solid #ffffff' }}
          aria-hidden="true"
        />
      );
    case 'cargadoresEv':
      return (
        <i
          className="chip-swatch-badge"
          style={{ background: '#059669', borderColor: '#fef08a' }}
          aria-hidden="true"
        >
          ⚡
        </i>
      );
    case 'arboladoRiesgo':
      return (
        <i
          className="chip-swatch"
          style={{ background: 'rgba(22, 163, 74, 0.45)', border: '1.5px solid #15803d', height: 8 }}
          aria-hidden="true"
        />
      );
    case 'estadiosAcarreo':
      return (
        <span className="chip-swatch-combo" aria-hidden="true">
          <i className="chip-swatch dot" style={{ background: '#7c3aed', border: '1.2px solid #ffffff' }} />
          <i className="chip-swatch dot" style={{ background: '#ea580c', border: '1.2px solid #fef08a' }} />
        </span>
      );
    case 'ochavas':
      return (
        <i
          className="chip-swatch dot"
          style={{ background: '#f59e0b', border: '1.5px solid #fef08a' }}
          aria-hidden="true"
        />
      );
    case 'driveways':
      return (
        <i
          className="chip-swatch dot"
          style={{ background: '#64748b', border: '1.5px solid #fde68a' }}
          aria-hidden="true"
        />
      );
    case 'reservas5m':
      return (
        <i
          className="chip-swatch dot"
          style={{ background: '#0284c7', border: '1.5px solid #ffffff' }}
          aria-hidden="true"
        />
      );
  }
}
