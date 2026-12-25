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
  onSnapshot,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
  type Timestamp,
} from 'firebase/firestore';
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
    email?: string | null;
    emailVerified?: boolean | null;
    isAnonymous?: boolean | null;
    tenantId?: string | null;
    providerInfo?: { providerId?: string | null; email?: string | null }[];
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
      userId: u?.uid,
      email: u?.email,
      emailVerified: u?.emailVerified,
      isAnonymous: u?.isAnonymous,
      tenantId: u?.tenantId,
      providerInfo:
        u?.providerData?.map((p) => ({ providerId: p.providerId, email: p.email })) || [],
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

function tsToMs(val: unknown): number {
  if (val && typeof val === 'object' && 'toMillis' in val) {
    return (val as Timestamp).toMillis();
  }
  return typeof val === 'number' ? val : Date.now();
}

// --- 1. Private User Parking Sessions (/parkingSessions) ---
export function subscribeUserSessions(
  uid: string,
  onData: (sessions: ParkingSession[]) => void,
  onError?: (err: Error) => void,
): Unsubscribe {
  const q = query(collection(db, 'parkingSessions'), where('ownerId', '==', uid), limit(50));
  return onSnapshot(
    q,
    (snap) => {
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
      onData(items);
    },
    (err) => {
      try {
        handleFirestoreError(err, OperationType.LIST, 'parkingSessions');
      } catch (wrapped) {
        onError?.(wrapped as Error);
      }
    },
  );
}

export async function saveParkingSession(
  input: Omit<ParkingSession, 'id' | 'ownerId' | 'active'>,
  existingActiveIds: string[],
): Promise<string> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');

  // Deactivate previous active sessions cleanly
  for (const oldId of existingActiveIds) {
    try {
      await updateDoc(doc(db, 'parkingSessions', oldId), {
        active: false,
        updatedAt: serverTimestamp(),
      });
    } catch {
      // ignore if already deleted
    }
  }

  try {
    const safeRule = Math.max(0, Math.min(6, Math.round(Number(input.rule) || 0)));
    const safeParkedAtMs = Number.isFinite(input.parkedAtMs)
      ? Math.round(input.parkedAtMs)
      : Math.round(getOfficialNowMs());
    const ref = await addDoc(collection(db, 'parkingSessions'), {
      ownerId: u.uid,
      lat: Number(input.lat.toFixed(6)),
      lng: Number(input.lng.toFixed(6)),
      street: input.street.slice(0, 120),
      altura: input.altura.slice(0, 40),
      lado: input.lado,
      barrio: input.barrio.slice(0, 60),
      rule: safeRule,
      tarifa: input.tarifa,
      blinkayAddress: input.blinkayAddress.slice(0, 120),
      parkedAtMs: safeParkedAtMs,
      stayHours: Math.max(1, Math.min(24, Math.round(input.stayHours))),
      reminderEnabled: Boolean(input.reminderEnabled),
      reminderLeadMin: Math.max(5, Math.min(720, Math.round(input.reminderLeadMin))),
      nextChangeMs: Math.round(input.nextChangeMs || 0),
      note: input.note.slice(0, 200),
      active: true,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    return ref.id;
  } catch (err) {
    handleFirestoreError(err, OperationType.CREATE, 'parkingSessions');
  }
}

export async function clearParkingSession(sessionId: string): Promise<void> {
  try {
    await deleteDoc(doc(db, 'parkingSessions', sessionId));
  } catch (err) {
    handleFirestoreError(err, OperationType.DELETE, `parkingSessions/${sessionId}`);
  }
}

// --- 2. Public Community Sign Reports (/signReports, on-demand + 15m local cache) ---
const REPORTS_CACHE_KEY = 'baquia_sign_reports_v1';
const REPORTS_CACHE_TTL_MS = 15 * 60_000;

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
    handleFirestoreError(err, OperationType.LIST, 'signReports');
  }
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

  // Never store email or '@' in public report — sanitized first name or generic alias only
  const rawToken = (u.displayName || '').trim().split(/\s+/)[0] || '';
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

// --- 3. Community Sign Votes (/signReportVotes, on-demand per selected report) ---
export async function fetchVotesForReport(reportId: string): Promise<SignReportVote[]> {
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
  }
}

export async function voteSignReport(
  reportId: string,
  vote: 'confirm' | 'gone',
): Promise<void> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');
  const voteId = `${reportId}_${u.uid}`;
  const voteRef = doc(db, 'signReportVotes', voteId);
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
