import { getAdminFirestore } from "@/lib/firebase/admin";
import {
  computeEffectiveState,
  DEFAULT_BILLING_CONFIG,
  legacyActiveSubscription,
  normalizeBillingConfig,
  normalizeSubscription,
  type BillingConfig,
  type TenantSubscription,
} from "@/lib/billing";

const CONFIG_DOC = "platformConfig/billing";

function clearInheritedEmulatorHosts() {
  if (process.env.USE_FIREBASE_EMULATORS === "true" || process.env.NEXT_PUBLIC_USE_EMULATORS === "true") return;
  delete process.env.FIRESTORE_EMULATOR_HOST;
  delete process.env.FIREBASE_STORAGE_EMULATOR_HOST;
  delete process.env.FIREBASE_AUTH_EMULATOR_HOST;
}

export async function getBillingConfig(): Promise<BillingConfig> {
  clearInheritedEmulatorHosts();
  const db = await getAdminFirestore();
  const snap = await db.doc(CONFIG_DOC).get();
  if (!snap.exists) return { ...DEFAULT_BILLING_CONFIG };
  return normalizeBillingConfig(snap.data());
}

export async function getTenantSubscription(tenantId: string): Promise<TenantSubscription> {
  clearInheritedEmulatorHosts();
  const db = await getAdminFirestore();
  const snap = await db.collection("tenants").doc(tenantId).get();
  if (!snap.exists) return legacyActiveSubscription();
  const data = snap.data() ?? {};
  if (!data.subscription) return legacyActiveSubscription();
  return normalizeSubscription(data.subscription);
}

export async function getTenantBillingBlock(tenantId: string) {
  try {
    const [config, sub] = await Promise.all([getBillingConfig(), getTenantSubscription(tenantId)]);
    const eff = computeEffectiveState(sub, config);
    return { ...eff, subscription: sub, config };
  } catch (error) {
    console.warn("[billing] No se pudo verificar estado de suscripción:", error);
    // Falla abierta para no tumbar servicio por un error transitorio; el backend de reglas/functions sigue protegiendo.
    return { effectiveStatus: "active" as const, daysRemaining: null, blocksOperations: false, subscription: legacyActiveSubscription(), config: { ...DEFAULT_BILLING_CONFIG } };
  }
}
