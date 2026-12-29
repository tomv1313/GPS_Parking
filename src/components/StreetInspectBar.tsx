import { useRef } from 'react';
import { Copy, ExternalLink, Eye } from 'lucide-react';
import { buildStreetInspectLinks } from '../core/streetLinks';

interface StreetInspectBarProps {
  lat: number;
  lng: number;
  address?: string;
  caption?: string;
  showMapillaryAttribution?: boolean;
  onCopied?: (label: string, value: string) => void;
}

function copyText(value: string, label: string, onCopied?: (label: string, value: string) => void) {
  const clean = value.trim();
  if (!clean) return;
  const done = () => onCopied?.(label, clean);
  if (navigator.clipboard?.writeText) {
    navigator.clipboard.writeText(clean).then(done).catch(done);
  } else {
    done();
  }
}

function LongPressCopyChip({
  prefix,
  value,
  label,
  onCopied,
}: {
  prefix: string;
  value: string;
  label: string;
  onCopied?: (label: string, value: string) => void;
}) {
  const timerRef = useRef<number | null>(null);

  const clearTimer = () => {
    if (timerRef.current !== null) {
      window.clearTimeout(timerRef.current);
      timerRef.current = null;
    }
  };

  const handlePointerDown = () => {
    clearTimer();
    timerRef.current = window.setTimeout(() => {
      timerRef.current = null;
      copyText(value, label, onCopied);
    }, 450);
  };

  return (
    <button
      type="button"
      onPointerDown={handlePointerDown}
      onPointerUp={clearTimer}
      onPointerLeave={clearTimer}
      onPointerCancel={clearTimer}
      onContextMenu={(e) => {
        e.preventDefault();
        clearTimer();
        copyText(value, label, onCopied);
      }}
      onClick={() => copyText(value, label, onCopied)}
      title={`Mantené presionado o tocá para copiar ${label.toLowerCase()}`}
      style={{
        display: 'inline-flex',
        alignItems: 'center',
        gap: 4,
        padding: '2px 6px',
        borderRadius: 6,
        border: '1px solid var(--border)',
        background: 'transparent',
        color: 'var(--muted)',
        fontSize: 10.5,
        cursor: 'pointer',
        textAlign: 'left',
        maxWidth: '100%',
      }}
    >
      <Copy size={11} style={{ flexShrink: 0 }} />
      <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
        {prefix}: {value}
      </span>
    </button>
  );
}

export function StreetInspectBar({
  lat,
  lng,
  address,
  caption = 'Ver en la calle / vista aérea:',
  showMapillaryAttribution = false,
  onCopied,
}: StreetInspectBarProps) {
  const links = buildStreetInspectLinks(lat, lng);
  const coordsText = `${lat.toFixed(5)}, ${lng.toFixed(5)}`;
  const cleanAddress = (address || '').trim();

  return (
    <div
      style={{
        paddingTop: 8,
        borderTop: '1px solid var(--border)',
        display: 'flex',
        flexDirection: 'column',
        gap: 6,
      }}
    >
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
        {cleanAddress && (
          <LongPressCopyChip
            prefix="Dirección"
            value={cleanAddress}
            label="Dirección"
            onCopied={onCopied}
          />
        )}
        <LongPressCopyChip
          prefix="Ubicación"
          value={coordsText}
          label="Ubicación"
          onCopied={onCopied}
        />
      </div>
      <div
        style={{
          fontSize: 11,
          color: 'var(--muted)',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 6,
          flexWrap: 'wrap',
        }}
      >
        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
          <Eye size={12} /> {caption}
        </span>
        {showMapillaryAttribution && (
          <span style={{ fontSize: 10 }}>Mapillary (CC BY-SA 4.0)</span>
        )}
      </div>
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
        {links.map((item) => (
          <a
            key={item.id}
            href={item.href}
            target="_blank"
            rel="noopener noreferrer"
            className="btn chip"
            title={item.title}
          >
            {item.label} <ExternalLink size={10} />
          </a>
        ))}
      </div>
    </div>
  );
}
