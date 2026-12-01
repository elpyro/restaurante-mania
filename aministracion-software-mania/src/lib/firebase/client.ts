import { getApp, getApps, initializeApp, type FirebaseApp } from "firebase/app";
import { getAuth, type Auth } from "firebase/auth";

function config() {
  const apiKey = process.env.NEXT_PUBLIC_FIREBASE_API_KEY;
  const authDomain = process.env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN;
  const projectId = process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID;
  const appId = process.env.NEXT_PUBLIC_FIREBASE_APP_ID;
  if (!apiKey || !projectId || !appId) return null;
  return { apiKey, authDomain, projectId, appId };
}

export function getFirebaseAuth(): Auth | null {
  if (typeof window === "undefined") return null;
  const cfg = config();
  if (!cfg) return null;
  const app: FirebaseApp = getApps().length ? getApp() : initializeApp(cfg);
  return getAuth(app);
}
