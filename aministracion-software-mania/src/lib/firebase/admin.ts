import { cert, getApps, initializeApp, type App } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, type Firestore } from "firebase-admin/firestore";

export class AdminUnavailableError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "AdminUnavailableError";
  }
}

let appPromise: Promise<App | null> | null = null;

function readServiceAccount() {
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw) as { client_email?: string; private_key?: string; project_id?: string };
    if (!parsed.client_email || !parsed.private_key) return null;
    return { clientEmail: parsed.client_email, privateKey: parsed.private_key, projectId: parsed.project_id };
  } catch {
    return null;
  }
}

function shouldUseEmulators() {
  return process.env.USE_FIREBASE_EMULATORS === "true" || process.env.NEXT_PUBLIC_USE_EMULATORS === "true";
}

function clearInheritedEmulatorHosts() {
  if (shouldUseEmulators()) return;
  // Evita que un entorno de desarrollo con emuladores activos secuestre el Admin SDK.
  delete process.env.FIRESTORE_EMULATOR_HOST;
  delete process.env.FIREBASE_STORAGE_EMULATOR_HOST;
  delete process.env.FIREBASE_AUTH_EMULATOR_HOST;
}

function resolveApp(): Promise<App | null> {
  if (!appPromise) {
    appPromise = (async () => {
      clearInheritedEmulatorHosts();
      const current = getApps();
      if (current.length > 0) return current[0]!;
      const account = readServiceAccount();
      if (account) {
        return initializeApp({
          credential: cert({ clientEmail: account.clientEmail, privateKey: account.privateKey, projectId: account.projectId }),
          ...(account.projectId ? { projectId: account.projectId } : {}),
        });
      }
      if (process.env.GOOGLE_APPLICATION_CREDENTIALS?.trim()) return initializeApp();
      return null;
    })().catch((e) => { appPromise = null; throw e; });
  }
  return appPromise;
}

export async function getAdminFirestore(): Promise<Firestore> {
  const app = await resolveApp();
  if (!app) throw new AdminUnavailableError("Firebase Admin no está configurado.");
  return getFirestore(app);
}

export async function verifyAdminIdToken(token: string) {
  const app = await resolveApp();
  if (!app) throw new AdminUnavailableError("Firebase Admin no está configurado.");
  const decoded = await getAuth(app).verifyIdToken(token);
  return { uid: decoded.uid, email: decoded.email ?? undefined };
}
