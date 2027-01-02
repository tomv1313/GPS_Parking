/**
 * Lazy loader for the Firebase Auth & Firestore bundle.
 * Keeps the initial JS payload free of Firebase for unauthenticated visitors browsing the CABA map,
 * while seamlessly auto-rehydrating returning signed-in users.
 */

export type FirebaseClientModule = typeof import('./client');

const AUTH_HINT_KEY = 'baquia_has_auth_v1';
let modulePromise: Promise<FirebaseClientModule> | null = null;

export function loadFirebaseClient(): Promise<FirebaseClientModule> {
  if (!modulePromise) {
    modulePromise = import('./client').catch((err) => {
      modulePromise = null;
      throw err;
    });
  }
  return modulePromise;
}

export function markAuthHint(signedIn: boolean): void {
  try {
    window.localStorage.setItem(AUTH_HINT_KEY, signedIn ? '1' : '0');
  } catch {
    // ignore
  }
}

export async function hasPriorFirebaseSession(): Promise<boolean> {
  try {
    const hint = window.localStorage.getItem(AUTH_HINT_KEY);
    if (hint === '1') return true;
    if (hint === '0') return false;
    if (typeof indexedDB !== 'undefined' && typeof indexedDB.databases === 'function') {
      const dbs = await indexedDB.databases();
      if (dbs.some((d) => d.name === 'firebaseLocalStorageDb')) return true;
    }
  } catch {
    // ignore
  }
  return false;
}
