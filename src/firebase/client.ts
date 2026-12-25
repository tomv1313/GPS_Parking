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
  getFirestore,
  onSnapshot,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  type Timestamp,
} from 'firebase/firestore';
import firebaseConfig from '../../firebase-applet-config.json';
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
  const q = query(collection(db, 'parkingSessions'), where('ownerId', '==', uid));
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
    const ref = await addDoc(collection(db, 'parkingSessions'), {
      ownerId: u.uid,
      lat: Number(input.lat.toFixed(6)),
      lng: Number(input.lng.toFixed(6)),
      street: input.street.slice(0, 120),
      altura: input.altura.slice(0, 40),
      lado: input.lado,
      barrio: input.barrio.slice(0, 60),
      rule: input.rule,
      tarifa: input.tarifa,
      blinkayAddress: input.blinkayAddress.slice(0, 120),
      parkedAtMs: Math.round(input.parkedAtMs),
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

// --- 2. Public Community Sign Reports (/signReports) ---
export function subscribePublicSignReports(
  onData: (reports: SignReport[]) => void,
  onError?: (err: Error) => void,
): Unsubscribe {
  const q = query(collection(db, 'signReports'), where('isPublic', '==', true));
  return onSnapshot(
    q,
    (snap) => {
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
      onData(items);
    },
    (err) => {
      try {
        handleFirestoreError(err, OperationType.LIST, 'signReports');
      } catch (wrapped) {
        onError?.(wrapped as Error);
      }
    },
  );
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
}): Promise<string> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');
  // Never store email in public report — first name or generic alias only
  const firstName = (u.displayName || '').trim().split(/\s+/)[0] || 'Conductor';
  try {
    const ref = await addDoc(collection(db, 'signReports'), {
      ownerId: u.uid,
      authorName: firstName.slice(0, 60),
      isPublic: true,
      lat: Number(input.lat.toFixed(6)),
      lng: Number(input.lng.toFixed(6)),
      street: input.street.slice(0, 120),
      altura: input.altura.slice(0, 40),
      lado: input.lado,
      barrio: input.barrio.slice(0, 60),
      category: input.category,
      schedule: input.schedule,
      note: input.note.trim().slice(0, 280),
      createdAt: serverTimestamp(),
    });
    return ref.id;
  } catch (err) {
    handleFirestoreError(err, OperationType.CREATE, 'signReports');
  }
}

export async function deleteSignReport(reportId: string): Promise<void> {
  try {
    await deleteDoc(doc(db, 'signReports', reportId));
  } catch (err) {
    handleFirestoreError(err, OperationType.DELETE, `signReports/${reportId}`);
  }
}

// --- 3. Community Sign Votes (/signReportVotes) ---
export function subscribeSignVotes(
  onData: (votes: SignReportVote[]) => void,
  onError?: (err: Error) => void,
): Unsubscribe {
  const q = query(collection(db, 'signReportVotes'), where('isPublic', '==', true));
  return onSnapshot(
    q,
    (snap) => {
      const items: SignReportVote[] = snap.docs.map((d) => {
        const data = d.data();
        return {
          id: d.id,
          ownerId: String(data.ownerId || ''),
          reportId: String(data.reportId || ''),
          vote: data.vote === 'gone' ? 'gone' : 'confirm',
          createdAtMs: tsToMs(data.createdAt),
        };
      });
      onData(items);
    },
    (err) => {
      try {
        handleFirestoreError(err, OperationType.LIST, 'signReportVotes');
      } catch (wrapped) {
        onError?.(wrapped as Error);
      }
    },
  );
}

export async function voteSignReport(
  reportId: string,
  vote: 'confirm' | 'gone',
  hasExistingVote = false,
): Promise<void> {
  const u = auth.currentUser;
  if (!u) throw new Error('AUTH_REQUIRED');
  const voteId = `${reportId}_${u.uid}`;
  const voteRef = doc(db, 'signReportVotes', voteId);
  try {
    if (hasExistingVote) {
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
      hasExistingVote ? OperationType.UPDATE : OperationType.CREATE,
      `signReportVotes/${voteId}`,
    );
  }
}
