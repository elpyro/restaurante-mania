import { FieldValue, type Firestore } from "firebase-admin/firestore";
import { getAdminFirestore } from "@/lib/firebase/admin";
import {
  computeEffectiveState, DEFAULT_APP_VERSION_CONFIG, DEFAULT_BILLING_CONFIG, legacyActiveSubscription,
  normalizeAppVersionConfig, normalizeBillingConfig, normalizeSubscription, type AppVersionConfig,
  type BillingAuditEntry, type BillingConfig, type TenantBillingRecord, type TenantSubscription,
} from "@/lib/billing";

const CONFIG_DOC = "platformConfig/billing";
const PLANS_DOC = "subscriptionPlans/config";
const APP_VERSION_DOC = "appConfig/android";
const AUDIT_COLLECTION = "adminAuditLogs";
const nowIso = () => new Date().toISOString();

export async function getBillingConfig(db?: Firestore): Promise<BillingConfig> {
  const firestore = db ?? (await getAdminFirestore());
  const snap = await firestore.doc(CONFIG_DOC).get();
  if (!snap.exists) return { ...DEFAULT_BILLING_CONFIG };
  return normalizeBillingConfig(snap.data());
}

export async function setBillingConfig(input: Partial<BillingConfig>, actor: { uid?: string; email?: string }): Promise<BillingConfig> {
  const db = await getAdminFirestore();
  const current = await getBillingConfig(db);
  const next = normalizeBillingConfig({ ...current, ...input, plans: { ...current.plans, ...(input.plans ?? {}) }, updatedAt: nowIso(), updatedBy: actor.email ?? actor.uid ?? "admin" });
  await db.doc(CONFIG_DOC).set(next, { merge: true });
  await db.doc(PLANS_DOC).set({ ...next, id: "config", kind: "subscription_plans" }, { merge: true });
  await db.collection(AUDIT_COLLECTION).add({ tenantId: "_platform", action: "billing_config_update", before: current, after: next, reason: null, note: "Actualización de configuración de planes", actorEmail: actor.email ?? null, actorUid: actor.uid ?? null, source: "admin-ui", createdAt: FieldValue.serverTimestamp(), createdAtIso: nowIso() });
  return next;
}

export async function getTenantSubscription(tenantId: string, db?: Firestore): Promise<TenantSubscription> {
  const firestore = db ?? (await getAdminFirestore());
  const snap = await firestore.collection("tenants").doc(tenantId).get();
  if (!snap.exists) return legacyActiveSubscription();
  const data = snap.data() ?? {};
  if (!data.subscription) return legacyActiveSubscription();
  return normalizeSubscription(data.subscription);
}

export async function setTenantSubscription(tenantId: string, subscription: TenantSubscription, actor: { uid?: string; email?: string }, meta?: { action?: string; reason?: string | null; note?: string | null }): Promise<TenantSubscription> {
  const db = await getAdminFirestore();
  const ref = db.collection("tenants").doc(tenantId);
  const snap = await ref.get();
  const before = snap.exists && snap.data()?.subscription ? normalizeSubscription(snap.data()?.subscription) : legacyActiveSubscription();
  const next: TenantSubscription = { ...subscription, updatedAt: nowIso(), updatedBy: actor.email ?? actor.uid ?? "admin" };
  await ref.set({ subscription: next, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  await db.collection(AUDIT_COLLECTION).add({ tenantId, action: meta?.action ?? "subscription_update", before, after: next, reason: meta?.reason ?? next.reason ?? null, note: meta?.note ?? next.note ?? null, actorEmail: actor.email ?? null, actorUid: actor.uid ?? null, source: "admin-ui", createdAt: FieldValue.serverTimestamp(), createdAtIso: nowIso() });
  return next;
}

export async function listTenantBillingRecords(): Promise<TenantBillingRecord[]> {
  const db = await getAdminFirestore();
  const config = await getBillingConfig(db);
  const tenantsSnap = await db.collection("tenants").get();
  const now = new Date();
  const records: TenantBillingRecord[] = tenantsSnap.docs.map((doc) => {
    const data = doc.data() ?? {};
    const name = (typeof data.name === "string" && data.name.trim()) || (typeof data.label === "string" && data.label.trim()) || doc.id;
    const hasSubscription = !!data.subscription && typeof data.subscription === "object";
    const sub = hasSubscription ? normalizeSubscription(data.subscription, now) : legacyActiveSubscription(now);
    const eff = computeEffectiveState(sub, config, now);
    return { tenantId: doc.id, name, subscription: sub, effectiveStatus: eff.effectiveStatus, daysRemaining: eff.daysRemaining, hasSubscription };
  });
  records.sort((a, b) => a.name.localeCompare(b.name, "es"));
  return records;
}

export async function listBillingAudit(limit = 100): Promise<BillingAuditEntry[]> {
  const db = await getAdminFirestore();
  const snap = await db.collection(AUDIT_COLLECTION).orderBy("createdAt", "desc").limit(limit).get();
  return snap.docs.map((doc) => {
    const d = doc.data() ?? {};
    const ts = d.createdAt;
    const createdAt = ts && typeof ts.toDate === "function" ? ts.toDate().toISOString() : (typeof d.createdAtIso === "string" ? d.createdAtIso : nowIso());
    return { id: doc.id, tenantId: String(d.tenantId ?? ""), action: String(d.action ?? ""), before: (d.before as TenantSubscription | null) ?? null, after: (d.after as TenantSubscription | null) ?? null, reason: typeof d.reason === "string" ? d.reason : null, note: typeof d.note === "string" ? d.note : null, actorEmail: typeof d.actorEmail === "string" ? d.actorEmail : null, actorUid: typeof d.actorUid === "string" ? d.actorUid : null, createdAt, source: (d.source as BillingAuditEntry["source"]) ?? "admin-ui" };
  });
}

export async function getAppVersionConfig(db?: Firestore): Promise<AppVersionConfig> {
  const firestore = db ?? (await getAdminFirestore());
  const snap = await firestore.doc(APP_VERSION_DOC).get();
  if (!snap.exists) return { ...DEFAULT_APP_VERSION_CONFIG };
  return normalizeAppVersionConfig(snap.data());
}

export async function setAppVersionConfig(input: Partial<AppVersionConfig>, actor: { uid?: string; email?: string }): Promise<AppVersionConfig> {
  const db = await getAdminFirestore();
  const current = await getAppVersionConfig(db);
  const next = normalizeAppVersionConfig({ ...current, ...input, updatedAt: nowIso(), updatedBy: actor.email ?? actor.uid ?? "admin" });
  await db.doc(APP_VERSION_DOC).set({ ...next, id: "android", kind: "app_version" }, { merge: true });
  await db.collection(AUDIT_COLLECTION).add({ tenantId: "_platform", action: "app_version_config_update", before: current, after: next, reason: null, note: "Actualización de configuración de versión APK", actorEmail: actor.email ?? null, actorUid: actor.uid ?? null, source: "admin-ui", createdAt: FieldValue.serverTimestamp(), createdAtIso: nowIso() });
  return next;
}
