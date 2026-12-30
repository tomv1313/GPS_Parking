import { useEffect, useState } from 'react';
import type { User } from 'firebase/auth';
import { Camera, ExternalLink, RefreshCw, ShieldCheck, Trash2 } from 'lucide-react';
import { t, type AppLang } from '../core/i18n';
import type { SignReport } from '../types/parking';

interface MapillarySignMatch {
  id: string;
  objectValue: string;
  distanceMeters: number;
  lastSeenDate: string | null;
  isPostReport: boolean;
}

interface MapillaryImageEvidence {
  id: string;
  capturedDate: string | null;
  distanceMeters: number;
  isPano: boolean;
  facingTarget: boolean;
  relationToReport: 'post_report' | 'pre_report' | 'unknown';
  deltaDaysFromReport: number | null;
  thumbUrl: string;
  viewerUrl: string;
}

interface MapillaryValidationResponse {
  ok: boolean;
  cached?: boolean;
  verdict:
    | 'corroborated'
    | 'conflict_post_report'
    | 'manual_review_post_report'
    | 'stale_imagery_do_not_reject'
    | 'no_coverage';
  confidence: 'high' | 'medium' | 'low' | 'none';
  canAutoReject: boolean;
  headline: string;
  explanation: string;
  reportDate: string | null;
  newestImageDate: string | null;
  hasPostReportImage: boolean;
  matchingSigns: MapillarySignMatch[];
  conflictingSigns: MapillarySignMatch[];
  images: MapillaryImageEvidence[];
  attribution: {
    provider: string;
    license: string;
    url: string;
    text: string;
  };
  message?: string;
}

interface MapillaryValidationCardProps {
  report: SignReport;
  user: User;
  onAdminDeleteReport: (reportId: string) => Promise<void>;
  lang?: AppLang;
}

function getVerdictBadge(
  verdict: MapillaryValidationResponse['verdict'],
  lang: AppLang,
): { cls: string; label: string } {
  switch (verdict) {
    case 'corroborated':
      return { cls: 'ok', label: t(lang, 'adminVerdictCorroborated') };
    case 'conflict_post_report':
      return { cls: 'danger', label: t(lang, 'adminVerdictConflict') };
    case 'manual_review_post_report':
      return { cls: 'info', label: t(lang, 'adminVerdictManualReview') };
    case 'stale_imagery_do_not_reject':
      return { cls: 'warn', label: t(lang, 'adminVerdictStale') };
    case 'no_coverage':
      return { cls: 'warn', label: t(lang, 'adminVerdictNoCoverage') };
  }
}

export default function MapillaryValidationCard({
  report,
  user,
  onAdminDeleteReport,
  lang = 'es',
}: MapillaryValidationCardProps) {
  const [loading, setLoading] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [result, setResult] = useState<MapillaryValidationResponse | null>(null);

  useEffect(() => {
    setResult(null);
    setError(null);
  }, [report.id]);

  const runValidation = async (bypassCache = false) => {
    setLoading(true);
    setError(null);
    try {
      const token = await user.getIdToken();
      const res = await fetch('/api/admin/validate-mapillary', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({
          lat: report.lat,
          lng: report.lng,
          category: report.category,
          reportedAtMs: report.createdAtMs || 0,
          radiusMeters: 45,
          bypassCache,
        }),
      });
      const data = (await res.json()) as MapillaryValidationResponse;
      if (!res.ok || !data.ok) {
        throw new Error(data.message || `HTTP ${res.status}`);
      }
      setResult(data);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Mapillary error');
    } finally {
      setLoading(false);
    }
  };

  const handleDelete = async () => {
    if (deleting) return;
    setDeleting(true);
    try {
      await onAdminDeleteReport(report.id);
    } finally {
      setDeleting(false);
    }
  };

  const badge = result ? getVerdictBadge(result.verdict, lang) : null;

  return (
    <div
      style={{
        marginTop: 6,
        padding: 8,
        borderRadius: 10,
        border: '1px solid var(--border)',
        background: 'var(--bg-soft, rgba(148,163,184,0.08))',
        display: 'flex',
        flexDirection: 'column',
        gap: 6,
      }}
    >
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
        <span style={{ fontSize: 11, fontWeight: 700, display: 'inline-flex', alignItems: 'center', gap: 4 }}>
          <ShieldCheck size={13} /> {t(lang, 'adminMapillaryTitle')}
        </span>
        <div style={{ display: 'flex', gap: 4 }}>
          <button
            type="button"
            className="btn chip primary"
            disabled={loading}
            onClick={() => void runValidation(Boolean(result))}
          >
            {loading ? <RefreshCw size={11} className="spin" /> : <Camera size={11} />}
            {loading
              ? t(lang, 'adminQuerying')
              : result
                ? t(lang, 'adminRevalidateBtn')
                : t(lang, 'adminValidateBtn')}
          </button>
          <button
            type="button"
            className="btn chip danger"
            disabled={deleting}
            title={t(lang, 'adminDeleteTitle')}
            onClick={() => void handleDelete()}
          >
            <Trash2 size={11} /> {deleting ? '…' : t(lang, 'remove')}
          </button>
        </div>
      </div>

      {error && (
        <div style={{ fontSize: 11, color: '#ef4444' }} role="alert">
          {error}
        </div>
      )}

      {result && badge && (
        <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
            <span className={`badge ${badge.cls}`}>{badge.label}</span>
            <span style={{ fontSize: 11, color: 'var(--muted)' }}>
              {t(lang, 'adminReportVsPhoto', {
                reportDate: result.reportDate || '—',
                photoDate: result.newestImageDate || '—',
              })}
              {result.cached ? t(lang, 'adminCachedTag') : ''}
            </span>
          </div>

          <div style={{ fontSize: 11.5, lineHeight: 1.4 }}>{result.explanation}</div>

          {result.matchingSigns.length > 0 && (
            <div style={{ fontSize: 11, color: 'var(--muted)' }}>
              <strong>{t(lang, 'adminDetectedSigns')}</strong>{' '}
              {result.matchingSigns
                .slice(0, 3)
                .map((s) => `${s.objectValue} (${s.distanceMeters} m${s.lastSeenDate ? `, ${s.lastSeenDate}` : ''})`)
                .join(' · ')}
            </div>
          )}

          {result.conflictingSigns.length > 0 && (
            <div style={{ fontSize: 11, color: '#ef4444' }}>
              <strong>{t(lang, 'adminConflictingSigns')}</strong>{' '}
              {result.conflictingSigns
                .slice(0, 3)
                .map((s) => `${s.objectValue} (${s.distanceMeters} m${s.lastSeenDate ? `, ${s.lastSeenDate}` : ''})`)
                .join(' · ')}
            </div>
          )}

          {result.images.length > 0 && (
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(110px, 1fr))', gap: 6 }}>
              {result.images.map((img) => (
                <a
                  key={img.id}
                  href={img.viewerUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  style={{
                    display: 'flex',
                    flexDirection: 'column',
                    borderRadius: 8,
                    overflow: 'hidden',
                    border: '1px solid var(--border)',
                    textDecoration: 'none',
                    color: 'inherit',
                  }}
                >
                  {img.thumbUrl && (
                    <img
                      src={img.thumbUrl}
                      alt={`Mapillary ${img.capturedDate || ''}`}
                      loading="lazy"
                      style={{ width: '100%', height: 74, objectFit: 'cover', display: 'block' }}
                    />
                  )}
                  <div
                    style={{
                      padding: '4px 6px',
                      fontSize: 10,
                      display: 'flex',
                      justifyContent: 'space-between',
                      alignItems: 'center',
                      gap: 4,
                    }}
                  >
                    <span>
                      {img.capturedDate || 's/f'} · {img.distanceMeters}m
                      {img.relationToReport === 'post_report' ? ' ✓post' : img.relationToReport === 'pre_report' ? ' ⚠pre' : ''}
                    </span>
                    <ExternalLink size={10} />
                  </div>
                </a>
              ))}
            </div>
          )}

          <div
            style={{
              fontSize: 10,
              color: 'var(--muted)',
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
              gap: 6,
            }}
          >
            <span>{result.attribution?.text || 'Mapillary (CC BY-SA 4.0)'}</span>
            <a
              href={result.attribution?.url || 'https://www.mapillary.com'}
              target="_blank"
              rel="noopener noreferrer"
              style={{ color: 'var(--accent)', display: 'inline-flex', alignItems: 'center', gap: 3 }}
            >
              Mapillary <ExternalLink size={10} />
            </a>
          </div>
        </div>
      )}
    </div>
  );
}
