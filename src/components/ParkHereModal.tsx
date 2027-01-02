import React, { useMemo, useState } from 'react';
import { Calendar, Car, Clock, X, AlertTriangle } from 'lucide-react';
import type { ParkingAlarmMode, ParkingSession, RuleCode } from '../types/parking';
import {
  artDateTimeToEpochMs,
  calcBlinkayCost,
  computeSessionAlarmTarget,
  evaluateVeredaWindow,
  fmtArtHM,
  fmtArtShort,
  fmtDuration,
  formatCabaAddress,
  toArtParts,
} from '../core/parkingRules';
import { AppLang, localizeParkingText, t } from '../core/i18n';
import {
  evaluateWebParkHereRestrictions,
  type ParkRestrictionAssessment,
  type ParkRestrictionSeverity,
  type WebParkHereDraft,
} from '../core/parkHereRestrictions';

export {
  evaluateWebParkHereRestrictions,
  type ParkRestrictionAssessment,
  type ParkRestrictionSeverity,
  type WebParkHereDraft,
};

export interface WebParkHereSubmitData {
  street: string;
  altura: string;
  note: string;
  stayHours: number;
  reminderEnabled: boolean;
  reminderLeadMin: number;
  nextChangeMs: number;
  plannedEndMs?: number;
  alarmMode: ParkingAlarmMode;
  customAlarmAtMs?: number;
}

interface ParkHereModalProps {
  draft: WebParkHereDraft;
  startMs: number;
  liveNowMs: number;
  initialStayHours: number;
  initialReminderEnabled: boolean;
  initialReminderLeadMin: number;
  holidayMap: Map<string, string>;
  existingSession: ParkingSession | null;
  editingSession?: ParkingSession | null;
  lang: AppLang;
  saving: boolean;
  onClose: () => void;
  onConfirm: (data: WebParkHereSubmitData) => void;
}

const STAY_CHOICES = [1, 2, 3, 4, 6, 8, 11, 12];
const LEAD_CHOICES = [10, 15, 20, 30, 45, 60];

function roundToNext15Min(epochMs: number): number {
  const step = 15 * 60_000;
  return Math.ceil(epochMs / step) * step;
}

function epochToArtInputs(epochMs: number): { date: string; time: string } {
  const p = toArtParts(epochMs);
  return {
    date: p.isoDate,
    time: `${String(p.hour).padStart(2, '0')}:${String(p.minute).padStart(2, '0')}`,
  };
}

export const ParkHereModal: React.FC<ParkHereModalProps> = ({
  draft,
  startMs,
  liveNowMs,
  initialStayHours,
  initialReminderEnabled,
  initialReminderLeadMin,
  holidayMap,
  existingSession,
  editingSession = null,
  lang,
  saving,
  onClose,
  onConfirm,
}) => {
  const isEditing = Boolean(editingSession);
  const defaultAddr = formatCabaAddress(draft.street, draft.altura);
  const [streetInput, setStreetInput] = useState(defaultAddr || draft.street);
  const [note, setNote] = useState(editingSession?.note ?? '');
  const [stayHours, setStayHours] = useState(
    Math.max(1, Math.min(72, Math.round(editingSession?.stayHours ?? initialStayHours))),
  );
  const [remEnabled, setRemEnabled] = useState(editingSession?.reminderEnabled ?? initialReminderEnabled);
  const [remLeadMin, setRemLeadMin] = useState(
    Math.max(5, Math.min(720, Math.round(editingSession?.reminderLeadMin ?? initialReminderLeadMin))),
  );

  // Advanced schedule state (calendar departure + exact alarm time)
  const hasSavedFixedEnd = Boolean(editingSession?.plannedEndMs && editingSession.plannedEndMs > startMs);
  const savedAlarmMode: ParkingAlarmMode = editingSession?.alarmMode ?? 'auto';
  const [advancedOpen, setAdvancedOpen] = useState(hasSavedFixedEnd || savedAlarmMode !== 'auto');
  const [useFixedEnd, setUseFixedEnd] = useState(hasSavedFixedEnd);
  const defaultFixedEnd = hasSavedFixedEnd
    ? editingSession!.plannedEndMs!
    : roundToNext15Min(startMs + stayHours * 3600_000);
  const [fixedEndDate, setFixedEndDate] = useState(() => epochToArtInputs(defaultFixedEnd).date);
  const [fixedEndTime, setFixedEndTime] = useState(() => epochToArtInputs(defaultFixedEnd).time);
  const [alarmMode, setAlarmMode] = useState<ParkingAlarmMode>(savedAlarmMode);
  const defaultCustomAlarm =
    editingSession?.customAlarmAtMs && editingSession.customAlarmAtMs > 0
      ? editingSession.customAlarmAtMs
      : defaultFixedEnd - remLeadMin * 60_000 > liveNowMs + 60_000
        ? defaultFixedEnd - remLeadMin * 60_000
        : roundToNext15Min(liveNowMs + 30 * 60_000);
  const [customAlarmDate, setCustomAlarmDate] = useState(() => epochToArtInputs(defaultCustomAlarm).date);
  const [customAlarmTime, setCustomAlarmTime] = useState(() => epochToArtInputs(defaultCustomAlarm).time);

  const fixedEndMs = useMemo(
    () => artDateTimeToEpochMs(fixedEndDate, fixedEndTime),
    [fixedEndDate, fixedEndTime],
  );
  const customAlarmMs = useMemo(
    () => artDateTimeToEpochMs(customAlarmDate, customAlarmTime),
    [customAlarmDate, customAlarmTime],
  );

  const fixedEndValid = Number.isFinite(fixedEndMs) && fixedEndMs > startMs;
  const customAlarmValid = Number.isFinite(customAlarmMs) && customAlarmMs > liveNowMs;

  const effectiveStayHours = useMemo(() => {
    if (useFixedEnd && fixedEndValid) {
      return Math.max(0.25, Math.min(72, (fixedEndMs - startMs) / 3600_000));
    }
    return stayHours;
  }, [useFixedEnd, fixedEndValid, fixedEndMs, startMs, stayHours]);

  const effectiveEndMs = useFixedEnd && fixedEndValid ? fixedEndMs : startMs + stayHours * 3600_000;
  const stayDurationMins = Math.max(15, Math.round((effectiveEndMs - startMs) / 60_000));

  const ev = useMemo(
    () =>
      evaluateVeredaWindow(
        draft.rule,
        startMs,
        effectiveStayHours,
        holidayMap,
        liveNowMs,
        Number(draft.conv || 0),
      ),
    [draft.rule, draft.conv, startMs, effectiveStayHours, holidayMap, liveNowMs],
  );

  const restrictions = useMemo(
    () => evaluateWebParkHereRestrictions(draft, ev, lang),
    [draft, ev, lang],
  );

  const alarmTarget = useMemo(
    () =>
      computeSessionAlarmTarget(
        {
          active: true,
          reminderEnabled: remEnabled,
          parkedAtMs: startMs,
          stayHours: effectiveStayHours,
          nextChangeMs: ev.nextChangeMs || 0,
          reminderLeadMin: remLeadMin,
          plannedEndMs: useFixedEnd && fixedEndValid ? fixedEndMs : undefined,
          alarmMode,
          customAlarmAtMs: alarmMode === 'custom_time' && customAlarmValid ? customAlarmMs : undefined,
        },
        liveNowMs,
      ),
    [
      remEnabled,
      startMs,
      effectiveStayHours,
      ev.nextChangeMs,
      remLeadMin,
      useFixedEnd,
      fixedEndValid,
      fixedEndMs,
      alarmMode,
      customAlarmValid,
      customAlarmMs,
      liveNowMs,
    ],
  );

  const isMetered = draft.rule === 5 || draft.rule === 6;
  const blinkayCost = isMetered ? calcBlinkayCost(ev.paidMins) : null;
  const fixedEndInvalid = useFixedEnd && !fixedEndValid;
  const customAlarmInvalid = remEnabled && alarmMode === 'custom_time' && !customAlarmValid;
  const hasLaterRuleChange =
    remEnabled &&
    alarmTarget !== null &&
    !alarmTarget.isRuleChange &&
    !alarmTarget.isCustomTime &&
    ev.nextChangeMs !== null &&
    ev.nextChangeMs > effectiveEndMs;

  const existingAddr = existingSession
    ? formatCabaAddress(existingSession.street, existingSession.altura) || existingSession.street
    : '';

  const alarmSubtitle = customAlarmInvalid
    ? t(lang, 'customTimeMustBeFuture')
    : !alarmTarget
      ? t(lang, 'alarmFallbackSub')
      : alarmTarget.isCustomTime
        ? t(lang, 'customAlarmPreview', { trigger: fmtArtShort(alarmTarget.triggerAtMs, liveNowMs, lang) })
        : t(lang, 'alarmPreviewSub', {
            trigger: fmtArtShort(alarmTarget.triggerAtMs, liveNowMs, lang),
            kind: alarmTarget.isRuleChange ? t(lang, 'ruleChangeKind') : t(lang, 'stayEndKind'),
            eventTime: fmtArtHM(alarmTarget.eventAtMs),
          });

  const applyQuickPreset = (hour: number, minute: number, addDays = 0) => {
    const p = toArtParts(startMs + addDays * 86400_000);
    const hm = `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
    let ms = artDateTimeToEpochMs(p.isoDate, hm);
    if (addDays === 0 && ms <= startMs + 10 * 60_000) {
      ms += 86400_000;
    }
    const next = epochToArtInputs(ms);
    setFixedEndDate(next.date);
    setFixedEndTime(next.time);
    setUseFixedEnd(true);
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (fixedEndInvalid || customAlarmInvalid || saving) return;
    const trimmed = streetInput.trim();
    const keepRaw = trimmed === defaultAddr;
    onConfirm({
      street: keepRaw ? draft.street : trimmed || draft.street,
      altura: keepRaw ? draft.altura : '',
      note: note.trim(),
      stayHours: effectiveStayHours,
      reminderEnabled: remEnabled,
      reminderLeadMin: remLeadMin,
      nextChangeMs: ev.nextChangeMs || 0,
      plannedEndMs: useFixedEnd && fixedEndMs > startMs ? fixedEndMs : undefined,
      alarmMode,
      customAlarmAtMs:
        remEnabled && alarmMode === 'custom_time' && customAlarmMs > liveNowMs ? customAlarmMs : undefined,
    });
  };

  return (
    <div
      className="modal-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label={t(lang, isEditing ? 'editParkHereTitle' : 'parkHereTitle')}
      onClick={onClose}
    >
      <div
        className="modal-card"
        style={{ maxWidth: 460, maxHeight: '90vh', overflowY: 'auto' }}
        onClick={(e) => e.stopPropagation()}
      >
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 8 }}>
          <div>
            <h3 style={{ margin: 0, fontSize: 16, display: 'flex', alignItems: 'center', gap: 6 }}>
              <Car size={18} color={isEditing ? '#ff0080' : 'var(--accent)'} />{' '}
              {t(lang, isEditing ? 'editParkHereTitle' : 'parkHereTitle')}
            </h3>
            <div style={{ fontSize: 11.5, color: 'var(--muted)', marginTop: 2, display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center' }}>
              <span>
                {draft.barrio ? `${draft.barrio} · ` : ''}
                {t(lang, 'startArtLabel', { time: fmtArtHM(startMs) })}
              </span>
              <span className="badge info" style={{ fontSize: 10, padding: '1px 6px' }}>
                {t(lang, isEditing ? 'parkSourceActiveSession' : 'parkSourceSelectedCurb')}
              </span>
            </div>
          </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label={t(lang, 'close')}>
            <X size={16} />
          </button>
        </div>

        {restrictions.severity !== 'none' && (
          <div
            data-testid="park-restriction-header-warning"
            role="alert"
            style={{
              marginTop: 10,
              padding: '9px 11px',
              borderRadius: 10,
              background:
                restrictions.severity === 'prohibited'
                  ? 'rgba(220,38,38,0.13)'
                  : 'rgba(217,119,6,0.13)',
              border: `1.5px solid ${
                restrictions.severity === 'prohibited'
                  ? 'rgba(220,38,38,0.55)'
                  : 'rgba(217,119,6,0.50)'
              }`,
              fontSize: 11.5,
              display: 'flex',
              flexDirection: 'column',
              gap: 4,
            }}
          >
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 6,
                fontWeight: 800,
                color: restrictions.severity === 'prohibited' ? '#dc2626' : '#b45309',
              }}
            >
              <AlertTriangle size={15} style={{ flexShrink: 0 }} />
              <span>
                {t(
                  lang,
                  restrictions.severity === 'prohibited'
                    ? 'parkRestrictionHeaderTitle'
                    : 'parkRestrictionCautionTitle',
                )}
              </span>
            </div>
            {restrictions.reasons.map((reason, idx) => (
              <div key={idx} style={{ paddingLeft: 21, lineHeight: 1.35 }}>
                • {reason}
              </div>
            ))}
            <div
              style={{
                paddingLeft: 21,
                fontSize: 10.5,
                color: 'var(--muted)',
                lineHeight: 1.35,
                marginTop: 2,
              }}
            >
              {t(lang, 'parkRestrictionOrientativeNote')}
            </div>
          </div>
        )}

        {existingSession && !isEditing && (
          <div
            style={{
              marginTop: 10,
              padding: '8px 10px',
              borderRadius: 10,
              background: 'rgba(245,158,11,0.14)',
              border: '1px solid rgba(245,158,11,0.45)',
              fontSize: 11.5,
              display: 'flex',
              gap: 6,
              alignItems: 'flex-start',
            }}
          >
            <AlertTriangle size={14} color="#d97706" style={{ flexShrink: 0, marginTop: 1 }} />
            <span>{t(lang, 'parkOverwriteWarn', { addr: existingAddr })}</span>
          </div>
        )}

        <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', gap: 10, marginTop: 12 }}>
          <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 11.5, fontWeight: 600 }}>
            {t(lang, 'streetRefLabel')}
            <input
              type="text"
              className="input"
              value={streetInput}
              onChange={(e) => setStreetInput(e.target.value)}
            />
          </label>

          <label style={{ display: 'flex', flexDirection: 'column', gap: 4, fontSize: 11.5, fontWeight: 600 }}>
            {t(lang, 'optionalNoteLabel')}
            <input
              type="text"
              className="input"
              value={note}
              maxLength={200}
              onChange={(e) => setNote(e.target.value)}
              placeholder={t(lang, 'optionalNoteLabel')}
            />
          </label>

          <div>
            <div style={{ fontSize: 12, fontWeight: 700, marginBottom: 6 }}>
              {useFixedEnd
                ? t(lang, 'stayUntilSummary', {
                    when: fmtArtShort(effectiveEndMs, liveNowMs, lang),
                    dur: fmtDuration(stayDurationMins),
                  })
                : `${t(lang, 'estimatedStayHours', { hours: stayHours })} (${t(lang, 'stayEndsAtSuffix', { when: fmtArtHM(effectiveEndMs) })})`}
            </div>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
              {STAY_CHOICES.map((h) => (
                <button
                  key={h}
                  type="button"
                  className={`btn chip ${!useFixedEnd && stayHours === h ? 'primary' : ''}`}
                  onClick={() => {
                    setUseFixedEnd(false);
                    setStayHours(h);
                  }}
                >
                  {h} h
                </button>
              ))}
            </div>
          </div>

          {blinkayCost && ev.paidMins > 0 && (
            <div
              style={{
                padding: '7px 10px',
                borderRadius: 10,
                background: 'rgba(59,130,246,0.12)',
                border: '1px solid rgba(59,130,246,0.35)',
                fontSize: 11.5,
                fontWeight: 600,
              }}
            >
              {draft.rule === 6
                ? t(lang, 'blinkayProgEstimate', {
                    dur: fmtDuration(ev.paidMins),
                    amount: blinkayCost.progresiva.toLocaleString('es-AR'),
                    steps: blinkayCost.progresivaSteps,
                  })
                : t(lang, 'blinkaySimpleEstimate', {
                    dur: fmtDuration(ev.paidMins),
                    amount: blinkayCost.simple.toLocaleString('es-AR'),
                  })}
            </div>
          )}

          <div
            style={{
              padding: '8px 10px',
              borderRadius: 10,
              border: '1px solid var(--border)',
              display: 'flex',
              flexDirection: 'column',
              gap: 6,
            }}
          >
            <label style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8, cursor: 'pointer' }}>
              <div>
                <div style={{ fontSize: 12.5, fontWeight: 700 }}>{t(lang, 'nativeAlarmSwitchTitle')}</div>
                <div style={{ fontSize: 11, color: customAlarmInvalid ? '#dc2626' : 'var(--muted)' }}>
                  {alarmSubtitle}
                </div>
              </div>
              <input
                type="checkbox"
                checked={remEnabled}
                onChange={(e) => setRemEnabled(e.target.checked)}
              />
            </label>

            {hasLaterRuleChange && ev.nextChangeMs && (
              <div style={{ fontSize: 11, color: 'var(--accent)', fontWeight: 600 }}>
                {t(lang, 'ruleChangeLaterHint', { when: fmtArtShort(ev.nextChangeMs, liveNowMs, lang) })}
              </div>
            )}

            {alarmTarget?.ruleChangeEarlierMs && (
              <div
                style={{
                  padding: '6px 8px',
                  borderRadius: 8,
                  background: 'rgba(239,68,68,0.12)',
                  border: '1px solid rgba(239,68,68,0.4)',
                  color: '#dc2626',
                  fontSize: 11,
                  fontWeight: 700,
                }}
              >
                {t(lang, 'ruleChangeEarlierWarn', {
                  when: fmtArtShort(alarmTarget.ruleChangeEarlierMs, liveNowMs, lang),
                })}
              </div>
            )}

            {remEnabled && alarmMode !== 'custom_time' && (
              <div>
                <div style={{ fontSize: 11.5, fontWeight: 600, marginBottom: 4 }}>
                  {t(lang, 'remindBeforeMin', { min: remLeadMin })}
                </div>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                  {LEAD_CHOICES.map((m) => (
                    <button
                      key={m}
                      type="button"
                      className={`btn chip ${remLeadMin === m ? 'primary' : ''}`}
                      onClick={() => setRemLeadMin(m)}
                    >
                      {m} min
                    </button>
                  ))}
                </div>
              </div>
            )}
          </div>

          {/* Collapsible Advanced Schedule (Fixed calendar departure / exact alarm time) */}
          <div
            style={{
              borderRadius: 10,
              border: `1px solid ${useFixedEnd || alarmMode !== 'auto' ? 'var(--accent)' : 'var(--border)'}`,
              overflow: 'hidden',
            }}
          >
            <button
              type="button"
              onClick={() => setAdvancedOpen((v) => !v)}
              style={{
                width: '100%',
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                gap: 8,
                padding: '9px 10px',
                background: 'transparent',
                border: 'none',
                color: 'inherit',
                cursor: 'pointer',
                textAlign: 'left',
              }}
            >
              <div style={{ display: 'flex', gap: 7, alignItems: 'center' }}>
                <Calendar size={15} color="var(--accent)" />
                <div>
                  <div style={{ fontSize: 12, fontWeight: 700 }}>{t(lang, 'advancedScheduleTitle')}</div>
                  <div style={{ fontSize: 10.5, color: 'var(--muted)' }}>{t(lang, 'advancedScheduleSub')}</div>
                </div>
              </div>
              <span style={{ fontSize: 12 }}>{advancedOpen ? '▲' : '▼'}</span>
            </button>

            {advancedOpen && (
              <div style={{ padding: '0 10px 10px', display: 'flex', flexDirection: 'column', gap: 8, borderTop: '1px solid var(--border)' }}>
                <label style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8, marginTop: 8, cursor: 'pointer' }}>
                  <div>
                    <div style={{ fontSize: 12, fontWeight: 700 }}>{t(lang, 'fixedStayEndSwitch')}</div>
                    <div style={{ fontSize: 10.5, color: 'var(--muted)' }}>{t(lang, 'fixedStayEndSub')}</div>
                  </div>
                  <input
                    type="checkbox"
                    checked={useFixedEnd}
                    onChange={(e) => setUseFixedEnd(e.target.checked)}
                  />
                </label>

                {useFixedEnd && (
                  <>
                    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                      <label style={{ display: 'flex', flexDirection: 'column', gap: 3, fontSize: 11 }}>
                        {t(lang, 'departureDateLabel')}
                        <input
                          type="date"
                          className="input"
                          value={fixedEndDate}
                          onChange={(e) => setFixedEndDate(e.target.value)}
                        />
                      </label>
                      <label style={{ display: 'flex', flexDirection: 'column', gap: 3, fontSize: 11 }}>
                        {t(lang, 'departureTimeLabel')}
                        <input
                          type="time"
                          className="input"
                          value={fixedEndTime}
                          onChange={(e) => setFixedEndTime(e.target.value)}
                        />
                      </label>
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      {[
                        { h: 17, m: 0, lbl: '17:00', d: 0 },
                        { h: 18, m: 0, lbl: '18:00', d: 0 },
                        { h: 20, m: 0, lbl: '20:00', d: 0 },
                        { h: 22, m: 0, lbl: '22:00', d: 0 },
                        { h: 8, m: 0, lbl: '08:00 +1d', d: 1 },
                      ].map((p) => (
                        <button
                          key={p.lbl}
                          type="button"
                          className="btn chip"
                          onClick={() => applyQuickPreset(p.h, p.m, p.d)}
                        >
                          {p.lbl}
                        </button>
                      ))}
                    </div>
                    {fixedEndInvalid && (
                      <div style={{ fontSize: 11, color: '#dc2626' }}>{t(lang, 'customTimeMustBeFuture')}</div>
                    )}
                  </>
                )}

                {remEnabled && (
                  <div>
                    <div style={{ fontSize: 11.5, fontWeight: 700, marginBottom: 4, display: 'flex', alignItems: 'center', gap: 5 }}>
                      <Clock size={13} /> {t(lang, 'alarmModeLabel')}
                    </div>
                    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5 }}>
                      {(['auto', 'rule_change', 'custom_time'] as ParkingAlarmMode[]).map((mode) => (
                        <button
                          key={mode}
                          type="button"
                          className={`btn chip ${alarmMode === mode ? 'primary' : ''}`}
                          onClick={() => setAlarmMode(mode)}
                        >
                          {mode === 'auto'
                            ? t(lang, 'alarmModeAuto')
                            : mode === 'rule_change'
                              ? t(lang, 'alarmModeRuleChange')
                              : t(lang, 'alarmModeCustomTime')}
                        </button>
                      ))}
                    </div>
                    <div style={{ fontSize: 10.5, color: 'var(--muted)', marginTop: 4 }}>
                      {alarmMode === 'auto'
                        ? t(lang, 'alarmModeAutoHint')
                        : alarmMode === 'rule_change'
                          ? t(lang, 'alarmModeRuleChangeHint')
                          : t(lang, 'alarmModeCustomTimeHint')}
                    </div>

                    {alarmMode === 'custom_time' && (
                      <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8, marginTop: 8 }}>
                        <label style={{ display: 'flex', flexDirection: 'column', gap: 3, fontSize: 11 }}>
                          {t(lang, 'customAlarmDateLabel')}
                          <input
                            type="date"
                            className="input"
                            value={customAlarmDate}
                            onChange={(e) => setCustomAlarmDate(e.target.value)}
                          />
                        </label>
                        <label style={{ display: 'flex', flexDirection: 'column', gap: 3, fontSize: 11 }}>
                          {t(lang, 'customAlarmTimeLabel')}
                          <input
                            type="time"
                            className="input"
                            value={customAlarmTime}
                            onChange={(e) => setCustomAlarmTime(e.target.value)}
                          />
                        </label>
                      </div>
                    )}
                  </div>
                )}
              </div>
            )}
          </div>

          <div style={{ fontSize: 10.5, color: 'var(--muted)', textAlign: 'center', lineHeight: 1.35 }}>
            {t(lang, 'parkDisclaimerShort')}
          </div>

          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
            <button type="button" className="btn" onClick={onClose}>
              {t(lang, 'cancel')}
            </button>
            <button
              type="submit"
              className="btn primary"
              disabled={saving || fixedEndInvalid || customAlarmInvalid}
            >
              {saving
                ? t(lang, 'loading')
                : isEditing
                  ? t(lang, 'saveAlarmChangesBtn')
                  : remEnabled
                    ? t(lang, 'saveCarAndAlarmBtn')
                    : t(lang, 'saveCarOnlyBtn')}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default ParkHereModal;
