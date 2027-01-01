import { useCallback, useEffect, useRef, useState } from 'react';
import { AlertTriangle, ExternalLink, X } from 'lucide-react';
import { t, type AppLang } from '../core/i18n';

interface LegalScrollwrapModalProps {
  lang: AppLang;
  mandatory: boolean;
  onAccept: () => void;
  onClose: () => void;
}

/**
 * Smart Scrollwrap + Checkbox Terms & Legal Disclaimer modal (v1).
 * When `mandatory` is true (first use), the user must scroll to the end of the
 * text (auto-unlocked if the full text already fits without scrolling) and check
 * the explicit acceptance box before "Continue" is enabled.
 */
export function LegalScrollwrapModal({
  lang,
  mandatory,
  onAccept,
  onClose,
}: LegalScrollwrapModalProps) {
  const scrollRef = useRef<HTMLDivElement | null>(null);
  const [reachedEnd, setReachedEnd] = useState<boolean>(!mandatory);
  const [checked, setChecked] = useState<boolean>(!mandatory);

  const evaluateScroll = useCallback(() => {
    if (!mandatory) return;
    const el = scrollRef.current;
    if (!el) return;
    if (el.scrollHeight <= el.clientHeight + 8 || el.scrollTop + el.clientHeight >= el.scrollHeight - 12) {
      setReachedEnd(true);
    }
  }, [mandatory]);

  useEffect(() => {
    if (!mandatory) return;
    const raf = window.requestAnimationFrame(evaluateScroll);
    window.addEventListener('resize', evaluateScroll);
    return () => {
      window.cancelAnimationFrame(raf);
      window.removeEventListener('resize', evaluateScroll);
    };
  }, [mandatory, evaluateScroll]);

  const canContinue = !mandatory || (reachedEnd && checked);

  return (
    <div
      className="modal-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label={t(lang, 'legalNoticeTitle')}
      style={{ zIndex: 1400 }}
      onClick={(e) => {
        if (!mandatory && e.target === e.currentTarget) {
          onClose();
        }
      }}
    >
      <div className="modal-card" style={{ maxWidth: 490 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10, gap: 8 }}>
          <strong style={{ fontSize: 15, display: 'flex', alignItems: 'center', gap: 6 }}>
            <AlertTriangle size={16} color="#d97706" />
            {t(lang, 'legalNoticeTitle')}
          </strong>
          {!mandatory && (
            <button
              type="button"
              className="btn chip"
              onClick={onClose}
              aria-label={t(lang, 'close')}
            >
              <X size={14} />
            </button>
          )}
        </div>

        <div
          ref={scrollRef}
          onScroll={evaluateScroll}
          style={{
            fontSize: 12.5,
            lineHeight: 1.55,
            whiteSpace: 'pre-line',
            color: 'var(--fg)',
            maxHeight: mandatory ? 210 : '55vh',
            overflowY: 'auto',
            padding: '10px 12px',
            borderRadius: 10,
            border: '1px solid var(--border)',
            background: 'var(--bg-soft, rgba(15, 23, 42, 0.04))',
          }}
        >
          {t(lang, 'legalNoticeBody')}
        </div>

        {mandatory && (
          <div style={{ marginTop: 10, display: 'flex', flexDirection: 'column', gap: 8 }}>
            {!reachedEnd && (
              <div style={{ fontSize: 11.5, color: '#d97706', fontWeight: 600 }}>
                ↓ {t(lang, 'legalScrollHint')}
              </div>
            )}
            <label
              style={{
                display: 'flex',
                alignItems: 'flex-start',
                gap: 8,
                fontSize: 12.5,
                lineHeight: 1.4,
                opacity: reachedEnd ? 1 : 0.55,
                cursor: reachedEnd ? 'pointer' : 'not-allowed',
                userSelect: 'none',
              }}
            >
              <input
                type="checkbox"
                checked={checked}
                disabled={!reachedEnd}
                onChange={(e) => setChecked(e.target.checked)}
                style={{ marginTop: 2, accentColor: '#2563eb' }}
              />
              <span>{t(lang, 'legalCheckboxLabel')}</span>
            </label>
          </div>
        )}

        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8, marginTop: 14, flexWrap: 'wrap' }}>
          <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
            <a
              href="/terms"
              target="_blank"
              rel="noopener noreferrer"
              className="btn chip"
              style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}
            >
              {t(lang, 'termsBtn')} <ExternalLink size={11} />
            </a>
            <a
              href="/privacy"
              target="_blank"
              rel="noopener noreferrer"
              className="btn chip"
              style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}
            >
              {t(lang, 'privacyPolicyBtn')} <ExternalLink size={11} />
            </a>
          </div>
          <button
            type="button"
            className="btn primary"
            disabled={!canContinue}
            style={{ opacity: canContinue ? 1 : 0.5, cursor: canContinue ? 'pointer' : 'not-allowed' }}
            onClick={() => {
              if (!canContinue) return;
              if (mandatory) {
                onAccept();
              } else {
                onClose();
              }
            }}
          >
            {mandatory ? t(lang, 'legalContinueBtn') : t(lang, 'close')}
          </button>
        </div>
      </div>
    </div>
  );
}
