import { ExternalLink, Eye } from 'lucide-react';
import { buildStreetInspectLinks } from '../core/streetLinks';

interface StreetInspectBarProps {
  lat: number;
  lng: number;
  caption?: string;
  showMapillaryAttribution?: boolean;
}

export function StreetInspectBar({
  lat,
  lng,
  caption = 'Ver en la calle / vista aérea:',
  showMapillaryAttribution = false,
}: StreetInspectBarProps) {
  const links = buildStreetInspectLinks(lat, lng);

  return (
    <div
      style={{
        paddingTop: 8,
        borderTop: '1px solid var(--border)',
        display: 'flex',
        flexDirection: 'column',
        gap: 5,
      }}
    >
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
