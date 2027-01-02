import { initializeApp } from 'firebase/app';
import {
  GoogleAuthProvider,
  getAuth,
  onAuthStateChanged,
  signInWithPopup,
  signOut,
  type Unsubscribe,
  type User,
} from 'firebase/auth';
import {
  addDoc,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  getFirestore,
  limit,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
  type Timestamp,
} from 'firebase/firestore/lite';
import firebaseConfig from '../../firebase-applet-config.json';
import { getOfficialNowMs } from '../core/officialClock';
import type {
  ParkingSession,
  RuleCode,
  SignReport,
  SignReportCategory,
  SignReportSchedule,
  SignReportVote,
} from '../types/parking';

const app = initializeApp(firebaseConfig);
export const db = getFirestore(app, firebaseConfig.firestoreDatabaseId);
export const auth = getAuth(app);

export enum OperationType {
  CREATE = 'create',
  UPDATE = 'update',
  DELETE = 'delete',
  LIST = 'list',
  GET = 'get',
  WRITE = 'write',
}

export interface FirestoreErrorInfo {
  error: string;
  operationType: OperationType;
  path: string | null;
  authInfo: {
    userId?: string | null;
    emailVerified?: boolean | null;
    isAnonymous?: boolean | null;
    tenantId?: string | null;
    providerIds?: (string | null)[];
  };
}

export function handleFirestoreError(
  error: unknown,
  operationType: OperationType,
  path: string | null,
): never {
  const u = auth.currentUser;
  const errInfo: FirestoreErrorInfo = {
    error: error instanceof Error ? error.message : String(error),
    operationType,
    path,
    authInfo: {
      userId: u?.uid ?? null,
      emailVerified: u?.emailVerified ?? null,
      isAnonymous: u?.isAnonymous ?? null,
      tenantId: u?.tenantId ?? null,
      providerIds: u?.providerData?.map((p) => p.providerId ?? null) || [],
    },
  };
  console.error('Firestore Error: ', JSON.stringify(errInfo));
  throw new Error(JSON.stringify(errInfo));
}

export function isEmbeddedPreview(): boolean {
  try {
    return window.self !== window.top;
  } catch {
    return true;
  }
}

export function getStandaloneAuthUrl(): string {
  const u = new URL(window.location.href);
  if (u.hostname === '127.0.0.1') {
    u.hostname = 'localhost';
  }
  return u.toString();
}

export interface SignInResult {
  user: User | null;
  needsExternalBrowser?: boolean;
  errorCode?: string;
}

/** Google Sign-In via signInWithPopup only, with 127.0.0.1 -> localhost guard and iframe fallback detection. */
export async function signInWithGoogle(): Promise<SignInResult> {
  const standaloneUrl = new URL(window.location.href);
  if (standaloneUrl.hostname === '127.0.0.1') {
    standaloneUrl.hostname = 'localhost';
    window.location.replace(standaloneUrl.toString());
    return { user: null };
  }
  try {
    const provider = new GoogleAuthProvider();
    const cred = await signInWithPopup(auth, provider);
    return { user: cred.user };
  } catch (err: unknown) {
    const code = (err as { code?: string })?.code || 'auth/unknown';
    const fallbackCodes = new Set([
      'auth/popup-blocked',
      'auth/popup-closed-by-user',
      'auth/cancelled-popup-request',
      'auth/unauthorized-domain',
    ]);
    return {
      user: null,
      needsExternalBrowser: isEmbeddedPreview() || fallbackCodes.has(code),
      errorCode: code,
    };
  }
}

export async function signOutUser(): Promise<void> {
  await signOut(auth);
}

export function subscribeAuth(cb: (user: User | null) => void): Unsubscribe {
  return onAuthStateChanged(auth, cb);
}

export async function requestMobileLinkCode(
  state?: string,
): Promise<{ code: string; expiresAtMs: number }> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');
  const idToken = await u.getIdToken();
  const refreshToken = typeof u.refreshToken === 'string' ? u.refreshToken : '';
  const cleanState =
    typeof state === 'string' && /^[A-Za-z0-9._-]{8,128}$/.test(state.trim())
      ? state.trim()
      : undefined;
  const res = await fetch('/api/auth/mobile-code', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${idToken}`,
    },
    body: JSON.stringify({
      refreshToken,
      ...(cleanState ? { state: cleanState } : {}),
    }),
  });
  const data = (await res.json().catch(() => ({}))) as {
    code?: string;
    expiresAtMs?: number;
    error?: string;
  };
  if (!res.ok || !data.code) {
    throw new Error(data.error || 'No se pudo generar el código de vinculación.');
  }
  return { code: data.code, expiresAtMs: Number(data.expiresAtMs || 0) };
}

function tsToMs(val: unknown): number {
  if (val && typeof val === 'object' && 'toMillis' in val) {
    return (val as Timestamp).toMillis();
  }
  return typeof val === 'number' ? val : Date.now();
}

// --- 1. Private User Parking Sessions (/parkingSessions, cached one-shot REST via firestore/lite) ---
const SESSIONS_CACHE_PREFIX = 'baquia_parking_sessions_v1_';
const SESSIONS_CACHE_TTL_MS = 15 * 60_000;
const sessionsInFlight = new Map<string, Promise<ParkingSession[]>>();

interface CachedSessionsPayload {
  fetchedAtMs: number;
  items: ParkingSession[];
}

function readSessionsCache(uid: string): CachedSessionsPayload | null {
  try {
    const raw = window.localStorage.getItem(`${SESSIONS_CACHE_PREFIX}${uid}`);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as CachedSessionsPayload;
    if (!parsed || !Array.isArray(parsed.items) || typeof parsed.fetchedAtMs !== 'number') {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

export function updateSessionsCache(uid: string, items: ParkingSession[]): void {
  try {
    const payload: CachedSessionsPayload = { fetchedAtMs: Date.now(), items };
    window.localStorage.setItem(`${SESSIONS_CACHE_PREFIX}${uid}`, JSON.stringify(payload));
  } catch {
    // ignore storage quota errors
  }
}

export function clearSessionsCache(uid?: string): void {
  try {
    if (uid) {
      window.localStorage.removeItem(`${SESSIONS_CACHE_PREFIX}${uid}`);
      return;
    }
    for (let i = window.localStorage.length - 1; i >= 0; i--) {
      const k = window.localStorage.key(i);
      if (k && k.startsWith(SESSIONS_CACHE_PREFIX)) {
        window.localStorage.removeItem(k);
      }
    }
  } catch {
    // ignore
  }
}

export async function fetchUserSessionsOnce(
  uid: string,
  options?: { force?: boolean },
): Promise<ParkingSession[]> {
  const force = Boolean(options?.force);
  const cached = readSessionsCache(uid);
  if (!force && cached && Date.now() - cached.fetchedAtMs < SESSIONS_CACHE_TTL_MS) {
    return cached.items;
  }

  const inflight = sessionsInFlight.get(uid);
  if (inflight) return inflight;

  let work!: Promise<ParkingSession[]>;
  work = (async (): Promise<ParkingSession[]> => {
    const q = query(collection(db, 'parkingSessions'), where('ownerId', '==', uid), limit(50));
    try {
      const snap = await getDocs(q);
      const items: ParkingSession[] = snap.docs.map((d) => {
        const data = d.data();
        return {
          id: d.id,
          ownerId: String(data.ownerId || ''),
          lat: Number(data.lat || 0),
          lng: Number(data.lng || 0),
          street: String(data.street || ''),
          altura: String(data.altura || ''),
          lado: (data.lado === 'I' || data.lado === 'D' ? data.lado : '') as 'I' | 'D' | '',
          barrio: String(data.barrio || ''),
          rule: Number(data.rule || 0) as RuleCode,
          tarifa: (data.tarifa === 'simple' || data.tarifa === 'progresiva' ? data.tarifa : '') as
            | ''
            | 'simple'
            | 'progresiva',
          blinkayAddress: String(data.blinkayAddress || ''),
          parkedAtMs: Number(data.parkedAtMs || Date.now()),
          stayHours: Number(data.stayHours || 3),
          reminderEnabled: Boolean(data.reminderEnabled),
          reminderLeadMin: Number(data.reminderLeadMin || 30),
          nextChangeMs: Number(data.nextChangeMs || 0),
          note: String(data.note || ''),
          active: Boolean(data.active),
        };
      });
      items.sort((a, b) => b.parkedAtMs - a.parkedAtMs);
      updateSessionsCache(uid, items);
      return items;
    } catch (err) {
      if (cached) return cached.items;
      handleFirestoreError(err, OperationType.LIST, 'parkingSessions');
    } finally {
      if (sessionsInFlight.get(uid) === work) {
        sessionsInFlight.delete(uid);
      }
    }
  })();

  sessionsInFlight.set(uid, work);
  return work;
}

export async function saveParkingSession(
  input: Omit<ParkingSession, 'id' | 'ownerId' | 'active'>,
  existingSessionIds: string[],
): Promise<ParkingSession> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');

  const safeRule = Math.max(0, Math.min(6, Math.round(Number(input.rule) || 0))) as RuleCode;
  const safeParkedAtMs = Number.isFinite(input.parkedAtMs)
    ? Math.round(input.parkedAtMs)
    : Math.round(getOfficialNowMs());
  const cleanLat = Number(input.lat.toFixed(6));
  const cleanLng = Number(input.lng.toFixed(6));
  const cleanStreet = input.street.slice(0, 120);
  const cleanAltura = input.altura.slice(0, 40);
  const cleanBarrio = input.barrio.slice(0, 60);
  const cleanBlinkay = input.blinkayAddress.slice(0, 120);
  const cleanStay = Math.max(1, Math.min(72, Math.round(input.stayHours)));
  const cleanLead = Math.max(5, Math.min(720, Math.round(input.reminderLeadMin)));
  const cleanNextChange = Math.round(input.nextChangeMs || 0);
  const cleanNote = input.note.slice(0, 200);

  let createdId = '';
  try {
    const ref = await addDoc(collection(db, 'parkingSessions'), {
      ownerId: u.uid,
      lat: cleanLat,
      lng: cleanLng,
      street: cleanStreet,
      altura: cleanAltura,
      lado: input.lado,
      barrio: cleanBarrio,
      rule: safeRule,
      tarifa: input.tarifa,
      blinkayAddress: cleanBlinkay,
      parkedAtMs: safeParkedAtMs,
      stayHours: cleanStay,
      reminderEnabled: Boolean(input.reminderEnabled),
      reminderLeadMin: cleanLead,
      nextChangeMs: cleanNextChange,
      note: cleanNote,
      active: true,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    createdId = ref.id;
  } catch (err) {
    handleFirestoreError(err, OperationType.CREATE, 'parkingSessions');
  }

  // Delete superseded sessions in parallel so accounts stay at <= 1 document
  // instead of accumulating up to 50 stale docs read on every session load.
  if (existingSessionIds.length > 0) {
    await Promise.allSettled(
      existingSessionIds
        .filter((oldId) => oldId && oldId !== createdId)
        .map((oldId) => deleteDoc(doc(db, 'parkingSessions', oldId))),
    );
  }

  const created: ParkingSession = {
    id: createdId,
    ownerId: u.uid,
    lat: cleanLat,
    lng: cleanLng,
    street: cleanStreet,
    altura: cleanAltura,
    lado: input.lado,
    barrio: cleanBarrio,
    rule: safeRule,
    tarifa: input.tarifa,
    blinkayAddress: cleanBlinkay,
    parkedAtMs: safeParkedAtMs,
    stayHours: cleanStay,
    reminderEnabled: Boolean(input.reminderEnabled),
    reminderLeadMin: cleanLead,
    nextChangeMs: cleanNextChange,
    note: cleanNote,
    active: true,
    ...(input.plannedEndMs ? { plannedEndMs: input.plannedEndMs } : {}),
    ...(input.alarmMode ? { alarmMode: input.alarmMode } : {}),
    ...(input.customAlarmAtMs ? { customAlarmAtMs: input.customAlarmAtMs } : {}),
  };
  updateSessionsCache(u.uid, [created]);
  return created;
}

export async function clearParkingSession(sessionId: string): Promise<void> {
  try {
    await deleteDoc(doc(db, 'parkingSessions', sessionId));
    const u = auth.currentUser;
    if (u) {
      const cached = readSessionsCache(u.uid);
      if (cached) {
        updateSessionsCache(
          u.uid,
          cached.items.filter((s) => s.id !== sessionId),
        );
      }
    }
  } catch (err) {
    handleFirestoreError(err, OperationType.DELETE, `parkingSessions/${sessionId}`);
  }
}

// --- 2. Public Community Sign Reports (/signReports, on-demand + 60m local cache + in-flight dedup) ---
const REPORTS_CACHE_KEY = 'baquia_sign_reports_v1';
const REPORTS_CACHE_TTL_MS = 60 * 60_000;
let reportsInFlight: Promise<{ items: SignReport[]; fromCache: boolean; fetchedAtMs: number }> | null =
  null;

interface CachedReportsPayload {
  fetchedAtMs: number;
  items: SignReport[];
}

function readReportsCache(): CachedReportsPayload | null {
  try {
    const raw = window.localStorage.getItem(REPORTS_CACHE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as CachedReportsPayload;
    if (!parsed || !Array.isArray(parsed.items) || typeof parsed.fetchedAtMs !== 'number') {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

export function updateSignReportsCache(items: SignReport[], fetchedAtMs = Date.now()): void {
  try {
    const payload: CachedReportsPayload = { fetchedAtMs, items };
    window.localStorage.setItem(REPORTS_CACHE_KEY, JSON.stringify(payload));
  } catch {
    // ignore storage quota or private mode failures
  }
}

export function prependSignReportToCache(report: SignReport): void {
  const cached = readReportsCache();
  if (!cached) return;
  const next = [report, ...cached.items.filter((x) => x.id !== report.id)].slice(0, 200);
  updateSignReportsCache(next, cached.fetchedAtMs);
}

export function clearSignReportsCache(): void {
  try {
    window.localStorage.removeItem(REPORTS_CACHE_KEY);
  } catch {
    // ignore
  }
}

export async function fetchPublicSignReports(options?: {
  force?: boolean;
}): Promise<{ items: SignReport[]; fromCache: boolean; fetchedAtMs: number }> {
  const force = Boolean(options?.force);
  const cached = readReportsCache();
  if (!force && cached && Date.now() - cached.fetchedAtMs < REPORTS_CACHE_TTL_MS) {
    return { items: cached.items, fromCache: true, fetchedAtMs: cached.fetchedAtMs };
  }

  if (!force && reportsInFlight) {
    return reportsInFlight;
  }

  let work!: Promise<{ items: SignReport[]; fromCache: boolean; fetchedAtMs: number }>;
  work = (async () => {
    const q = query(collection(db, 'signReports'), where('isPublic', '==', true), limit(200));
    try {
      const snap = await getDocs(q);
      const items: SignReport[] = snap.docs.map((d) => {
        const data = d.data();
        return {
          id: d.id,
          ownerId: String(data.ownerId || ''),
          authorName: String(data.authorName || 'Conductor'),
          isPublic: Boolean(data.isPublic),
          lat: Number(data.lat || 0),
          lng: Number(data.lng || 0),
          street: String(data.street || ''),
          altura: String(data.altura || ''),
          lado: (data.lado === 'I' || data.lado === 'D' ? data.lado : '') as 'I' | 'D' | '',
          barrio: String(data.barrio || ''),
          category: (data.category || 'no_parking') as SignReportCategory,
          schedule: (data.schedule || '24h') as SignReportSchedule,
          note: String(data.note || ''),
          createdAtMs: tsToMs(data.createdAt),
        };
      });
      items.sort((a, b) => b.createdAtMs - a.createdAtMs);
      const nowMs = Date.now();
      updateSignReportsCache(items, nowMs);
      return { items, fromCache: false, fetchedAtMs: nowMs };
    } catch (err) {
      if (cached) {
        return { items: cached.items, fromCache: true, fetchedAtMs: cached.fetchedAtMs };
      }
      handleFirestoreError(err, OperationType.LIST, 'signReports');
    } finally {
      if (reportsInFlight === work) {
        reportsInFlight = null;
      }
    }
  })();

  reportsInFlight = work;
  return work;
}

export async function createSignReport(input: {
  lat: number;
  lng: number;
  street: string;
  altura: string;
  lado: 'I' | 'D' | '';
  barrio: string;
  category: SignReportCategory;
  schedule: SignReportSchedule;
  note: string;
}): Promise<SignReport> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');

  // Never store email, '@', or newlines in public report — sanitized first name or generic alias only
  const rawDisplay = (u.displayName || '').trim();
  const cleanDisplay = rawDisplay.includes('@')
    ? ''
    : rawDisplay.replace(/[\r\n\t]+/g, ' ').trim();
  const rawToken = cleanDisplay.split(/\s+/)[0] || '';
  const safeAuthor =
    rawToken && !rawToken.includes('@') ? rawToken.slice(0, 40) : 'Conductor';

  const limitRef = doc(db, 'userReportLimits', u.uid);
  const limitSnap = await getDoc(limitRef);
  if (limitSnap.exists()) {
    const prevMs = tsToMs(limitSnap.data().lastReportAt);
    const elapsedMs = getOfficialNowMs() - prevMs;
    if (elapsedMs >= 0 && elapsedMs < 60_000) {
      const waitSec = Math.max(1, Math.ceil((60_000 - elapsedMs) / 1000));
      throw new Error(`RATE_LIMIT_ACTIVE:${waitSec}`);
    }
  }

  const reportRef = doc(collection(db, 'signReports'));
  const cleanLat = Number(input.lat.toFixed(6));
  const cleanLng = Number(input.lng.toFixed(6));
  const cleanStreet = input.street.trim().slice(0, 120);
  const cleanAltura = input.altura.trim().slice(0, 40);
  const cleanBarrio = input.barrio.trim().slice(0, 60);
  const cleanNote = input.note.trim().slice(0, 280);

  const batch = writeBatch(db);
  batch.set(reportRef, {
    ownerId: u.uid,
    authorName: safeAuthor,
    isPublic: true,
    lat: cleanLat,
    lng: cleanLng,
    street: cleanStreet,
    altura: cleanAltura,
    lado: input.lado,
    barrio: cleanBarrio,
    category: input.category,
    schedule: input.schedule,
    note: cleanNote,
    createdAt: serverTimestamp(),
  });

  if (limitSnap.exists()) {
    batch.update(limitRef, {
      lastReportAt: serverTimestamp(),
      lastReportId: reportRef.id,
    });
  } else {
    batch.set(limitRef, {
      ownerId: u.uid,
      lastReportAt: serverTimestamp(),
      lastReportId: reportRef.id,
    });
  }

  try {
    await batch.commit();
    return {
      id: reportRef.id,
      ownerId: u.uid,
      authorName: safeAuthor,
      isPublic: true,
      lat: cleanLat,
      lng: cleanLng,
      street: cleanStreet,
      altura: cleanAltura,
      lado: input.lado,
      barrio: cleanBarrio,
      category: input.category,
      schedule: input.schedule,
      note: cleanNote,
      createdAtMs: getOfficialNowMs(),
    };
  } catch (err) {
    handleFirestoreError(err, OperationType.CREATE, `signReports/${reportRef.id}`);
  }
}

export async function deleteSignReport(reportId: string): Promise<void> {
  try {
    await deleteDoc(doc(db, 'signReports', reportId));
  } catch (err) {
    handleFirestoreError(err, OperationType.DELETE, `signReports/${reportId}`);
  }
}

// --- 3. Community Sign Votes (/signReportVotes, on-demand + persistent cache + in-flight dedup) ---
const VOTES_CACHE_KEY = 'baquia_report_votes_v1';
const VOTES_CACHE_TTL_MS = 15 * 60_000;
const MAX_CACHED_VOTE_SUMMARIES = 60;
const votesInFlight = new Map<string, Promise<SignReportVote[]>>();

export interface CachedVoteSummary {
  confirm: number;
  gone: number;
  mine?: 'confirm' | 'gone';
  uid: string;
  loadedAtMs: number;
}

function readVotesCacheMap(): Record<string, CachedVoteSummary> {
  try {
    const raw = window.localStorage.getItem(VOTES_CACHE_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw) as Record<string, CachedVoteSummary>;
    return parsed && typeof parsed === 'object' ? parsed : {};
  } catch {
    return {};
  }
}

export function getCachedVoteSummary(reportId: string, uid: string): CachedVoteSummary | null {
  const map = readVotesCacheMap();
  const entry = map[reportId];
  if (
    !entry ||
    entry.uid !== uid ||
    typeof entry.loadedAtMs !== 'number' ||
    Date.now() - entry.loadedAtMs >= VOTES_CACHE_TTL_MS
  ) {
    return null;
  }
  return entry;
}

export function saveCachedVoteSummary(reportId: string, summary: CachedVoteSummary): void {
  try {
    const map = readVotesCacheMap();
    map[reportId] = summary;
    const keys = Object.keys(map);
    if (keys.length > MAX_CACHED_VOTE_SUMMARIES) {
      keys
        .sort((a, b) => (map[a]?.loadedAtMs || 0) - (map[b]?.loadedAtMs || 0))
        .slice(0, keys.length - MAX_CACHED_VOTE_SUMMARIES)
        .forEach((k) => delete map[k]);
    }
    window.localStorage.setItem(VOTES_CACHE_KEY, JSON.stringify(map));
  } catch {
    // ignore
  }
}

export function clearVotesCache(): void {
  try {
    window.localStorage.removeItem(VOTES_CACHE_KEY);
  } catch {
    // ignore
  }
}

export async function fetchVotesForReport(reportId: string): Promise<SignReportVote[]> {
  const existing = votesInFlight.get(reportId);
  if (existing) return existing;

  let work!: Promise<SignReportVote[]>;
  work = (async (): Promise<SignReportVote[]> => {
    const q = query(
      collection(db, 'signReportVotes'),
      where('isPublic', '==', true),
      where('reportId', '==', reportId),
      limit(200),
    );
    try {
      const snap = await getDocs(q);
      return snap.docs.map((d) => {
        const data = d.data();
        return {
          id: d.id,
          ownerId: String(data.ownerId || ''),
          reportId: String(data.reportId || ''),
          vote: data.vote === 'gone' ? 'gone' : 'confirm',
          createdAtMs: tsToMs(data.createdAt),
        };
      });
    } catch (err) {
      handleFirestoreError(err, OperationType.LIST, `signReportVotes?reportId=${reportId}`);
    } finally {
      if (votesInFlight.get(reportId) === work) {
        votesInFlight.delete(reportId);
      }
    }
  })();

  votesInFlight.set(reportId, work);
  return work;
}

export async function voteSignReport(
  reportId: string,
  vote: 'confirm' | 'gone',
  options?: { knownExistingVote?: 'confirm' | 'gone' },
): Promise<void> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');
  if (options?.knownExistingVote === vote) return;

  const voteId = `${reportId}_${u.uid}`;
  const voteRef = doc(db, 'signReportVotes', voteId);

  // Fast path: when caller already knows whether the user voted on this report,
  // avoid the extra getDoc() read on every vote.
  if (options?.knownExistingVote) {
    try {
      await updateDoc(voteRef, {
        vote,
        updatedAt: serverTimestamp(),
      });
      return;
    } catch {
      // Fall through to checked path if doc was removed externally
    }
  }

  let exists = false;
  try {
    const existing = await getDoc(voteRef);
    exists = existing.exists();
    if (exists) {
      await updateDoc(voteRef, {
        vote,
        updatedAt: serverTimestamp(),
      });
    } else {
      await setDoc(voteRef, {
        ownerId: u.uid,
        reportId,
        isPublic: true,
        vote,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }
  } catch (err) {
    handleFirestoreError(
      err,
      exists ? OperationType.UPDATE : OperationType.CREATE,
      `signReportVotes/${voteId}`,
    );
  }
}

// --- 4. Private User Preferences Cloud Backup (/userPreferences/{uid}) ---

export interface CloudPreferencesBackup {
  preferencesJson: string;
  version: number;
  updatedAtMs: number;
}

export async function savePreferencesBackupToCloud(preferencesJson: string): Promise<void> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');
  const trimmed = preferencesJson.trim();
  const byteLength = new TextEncoder().encode(trimmed).length;
  if (byteLength < 2 || byteLength > 16384) {
    throw new Error('PREFERENCES_SIZE_INVALID');
  }
  const ref = doc(db, 'userPreferences', u.uid);
  try {
    await setDoc(ref, {
      ownerId: u.uid,
      preferencesJson: trimmed,
      version: 1,
      updatedAt: serverTimestamp(),
    });
  } catch (err) {
    handleFirestoreError(err, OperationType.WRITE, `userPreferences/${u.uid}`);
  }
}

export async function loadPreferencesBackupFromCloud(): Promise<CloudPreferencesBackup | null> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');
  const ref = doc(db, 'userPreferences', u.uid);
  try {
    const snap = await getDoc(ref);
    if (!snap.exists()) return null;
    const data = snap.data();
    const json = typeof data.preferencesJson === 'string' ? data.preferencesJson : '';
    if (!json) return null;
    return {
      preferencesJson: json,
      version: typeof data.version === 'number' ? data.version : 1,
      updatedAtMs: tsToMs(data.updatedAt),
    };
  } catch (err) {
    handleFirestoreError(err, OperationType.GET, `userPreferences/${u.uid}`);
  }
}

