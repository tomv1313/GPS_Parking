import { createContext, useContext, useRef } from 'react';
import { Copy, ExternalLink, Eye, Route } from 'lucide-react';
import {
  formatCoordinates,
  t,
  type AppLang,
  type CoordinateFormat,
} from '../core/i18n';
import { buildPreferredNavLink, buildStreetInspectLinks } from '../core/streetLinks';
import type { PreferredNavApp } from '../core/preferences';

export interface StreetRouteContextValue {
  onCalculateRoute: (target: { lng: number; lat: number; label: string }) => void;
  routeLoading: boolean;
}

export const StreetRouteContext = createContext<StreetRouteContextValue | null>(null);

interface StreetInspectBarProps {
  lat: number;
  lng: number;
  address?: string;
  caption?: string;
  showMapillaryAttribution?: boolean;
  onCalculateRoute?: () => void;
  routeLoading?: boolean;
  onCopied?: (label: string, value: string) => void;
  lang?: AppLang;
  coordinateFormat?: CoordinateFormat;
  preferredNavApp?: PreferredNavApp;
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
  hint,
  onCopied,
}: {
  prefix: string;
  value: string;
  label: string;
  hint: string;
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
      title={hint}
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
  caption,
  showMapillaryAttribution = false,
  onCalculateRoute,
  routeLoading,
  onCopied,
  lang = 'es',
  coordinateFormat = 'decimal',
  preferredNavApp = 'ask',
}: StreetInspectBarProps) {
  const routeCtx = useContext(StreetRouteContext);
  const links = buildStreetInspectLinks(lat, lng);
  const navLink = buildPreferredNavLink(lat, lng, preferredNavApp);
  const coordsText = formatCoordinates(lat, lng, coordinateFormat);
  const cleanAddress = (address || '').trim();
  const addrLabel = t(lang, 'inspectAddressPrefix');
  const locLabel = t(lang, 'inspectLocationPrefix');
  const effectiveCaption = caption ?? t(lang, 'inspectCaptionDefault');
  const effectiveLoading = routeLoading ?? routeCtx?.routeLoading ?? false;
  const effectiveRouteAction =
    onCalculateRoute ??
    (routeCtx
      ? () =>
          routeCtx.onCalculateRoute({
            lng,
            lat,
            label: cleanAddress || coordsText,
          })
      : undefined);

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
            prefix={addrLabel}
            value={cleanAddress}
            label={addrLabel}
            hint={t(lang, 'inspectCopyTooltip', { field: addrLabel.toLowerCase() })}
            onCopied={onCopied}
          />
        )}
        <LongPressCopyChip
          prefix={locLabel}
          value={coordsText}
          label={locLabel}
          hint={t(lang, 'inspectCopyTooltip', { field: locLabel.toLowerCase() })}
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
          <Eye size={12} /> {effectiveCaption}
        </span>
        {showMapillaryAttribution && (
          <span style={{ fontSize: 10 }}>Mapillary (CC BY-SA 4.0)</span>
        )}
      </div>
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
        {effectiveRouteAction && (
          <button
            type="button"
            className="btn chip primary"
            disabled={effectiveLoading}
            onClick={effectiveRouteAction}
            title={t(lang, 'routeOnMapBtn')}
          >
            <Route size={12} />{' '}
            {effectiveLoading ? t(lang, 'routeCalculating') : t(lang, 'routeOnMapBtn')}
          </button>
        )}
        <a
          href={navLink.href}
          target="_blank"
          rel="noopener noreferrer"
          className={effectiveRouteAction ? 'btn chip' : 'btn chip primary'}
          title={`${t(lang, 'directionsBtn')} (${navLink.appLabel})`}
        >
          {t(lang, 'directionsBtn')} · {navLink.appLabel} <ExternalLink size={10} />
        </a>
        {links.map((item) => (
          <a
            key={item.id}
            href={item.href}
            target="_blank"
            rel="noopener noreferrer"
            className="btn chip"
            title={item.title}
          >
            {item.id === 'satellite' ? t(lang, 'linkSatellite') : item.label} <ExternalLink size={10} />
          </a>
        ))}
      </div>
    </div>
  );
}
