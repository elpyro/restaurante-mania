export type BillingStatus = "trialing" | "active" | "grace" | "blocked" | "free";
export type BillingPeriod = "monthly" | "quarterly" | "annual";
export type PlanTier = "basic" | "premium";

export interface BillingPlanConfig {
  label: string;
  months: number;
  price: number | null;
  active: boolean;
  basicPrice: number | null;
  premiumPrice: number | null;
}

export interface BillingConfig {
  currency: string;
  trialDaysDefault: number;
  graceDaysDefault: number;
  plans: Record<BillingPeriod, BillingPlanConfig>;
  updatedAt?: string;
  updatedBy?: string;
}

export interface TenantSubscription {
  status: BillingStatus;
  plan: BillingPeriod | "free" | null;
  tier: PlanTier;
  trialEndsAt: string | null;
  activeUntil: string | null;
  graceEndsAt: string | null;
  blockedAt: string | null;
  reason: string | null;
  note: string | null;
  price: number | null;
  currency: string;
  updatedAt: string | null;
  updatedBy: string | null;
}

export interface TenantBillingRecord {
  tenantId: string;
  name: string;
  subscription: TenantSubscription;
  effectiveStatus: BillingStatus;
  daysRemaining: number | null;
  hasSubscription: boolean;
}

export interface BillingAuditEntry {
  id: string;
  tenantId: string;
  action: string;
  before: TenantSubscription | null;
  after: TenantSubscription | null;
  reason: string | null;
  note: string | null;
  actorEmail: string | null;
  actorUid: string | null;
  createdAt: string;
  source: "admin-ui" | "script" | "system";
}

export const BILLING_PERIOD_MONTHS: Record<BillingPeriod, number> = { monthly: 1, quarterly: 3, annual: 12 };

export const DEFAULT_BILLING_CONFIG: BillingConfig = {
  currency: "COP",
  trialDaysDefault: 14,
  graceDaysDefault: 15,
  plans: {
    monthly: { label: "Mensual", months: 1, price: null, active: true, basicPrice: null, premiumPrice: null },
    quarterly: { label: "Trimestral", months: 3, price: null, active: true, basicPrice: null, premiumPrice: null },
    annual: { label: "Anual", months: 12, price: null, active: true, basicPrice: null, premiumPrice: null },
  },
};

export const BILLING_STATUS_LABELS: Record<BillingStatus, string> = {
  trialing: "Prueba", active: "Activa", grace: "Gracia", blocked: "Bloqueada", free: "Gratis",
};

export const PLAN_TIER_LABELS: Record<PlanTier, string> = { basic: "Básico", premium: "Premium" };

export function normalizeTier(raw: unknown): PlanTier {
  return raw === "basic" ? "basic" : "premium";
}

export function hasInventoryFeature(sub: Pick<TenantSubscription, "tier"> | null | undefined): boolean {
  return normalizeTier(sub?.tier) === "premium";
}

export function addDays(date: Date, days: number): Date { const d = new Date(date); d.setDate(d.getDate() + days); return d; }
export function addMonths(date: Date, months: number): Date {
  const d = new Date(date); const day = d.getDate(); d.setMonth(d.getMonth() + months); if (d.getDate() < day) d.setDate(0); return d;
}
export function parseIsoDate(value: unknown): Date | null {
  if (typeof value !== "string" || !value.trim()) return null;
  const d = new Date(value); return Number.isNaN(d.getTime()) ? null : d;
}

export function legacyActiveSubscription(now = new Date()): TenantSubscription {
  return { status: "active", plan: null, tier: "premium", trialEndsAt: null, activeUntil: null, graceEndsAt: null, blockedAt: null, reason: null, note: "Grandfathered - tenant existente", price: null, currency: "COP", updatedAt: now.toISOString(), updatedBy: "system:migration" };
}

export function normalizeSubscription(raw: unknown, now = new Date()): TenantSubscription {
  const base = legacyActiveSubscription(now);
  if (!raw || typeof raw !== "object") return base;
  const r = raw as Record<string, unknown>;
  const allowed: BillingStatus[] = ["trialing", "active", "grace", "blocked", "free"];
  const status = allowed.includes(r.status as BillingStatus) ? (r.status as BillingStatus) : base.status;
  const plan = r.plan;
  const normalizedPlan = plan === "monthly" || plan === "quarterly" || plan === "annual" || plan === "free" || plan === null ? plan as TenantSubscription["plan"] : null;
  const asIso = (v: unknown) => parseIsoDate(v)?.toISOString() ?? null;
  const asString = (v: unknown) => typeof v === "string" && v.trim() ? v.trim() : null;
  const asNumber = (v: unknown) => typeof v === "number" && Number.isFinite(v) ? v : null;
  return { status, plan: normalizedPlan, tier: normalizeTier(r.tier), trialEndsAt: asIso(r.trialEndsAt), activeUntil: asIso(r.activeUntil), graceEndsAt: asIso(r.graceEndsAt), blockedAt: asIso(r.blockedAt), reason: asString(r.reason), note: asString(r.note), price: asNumber(r.price), currency: asString(r.currency) ?? "COP", updatedAt: asIso(r.updatedAt), updatedBy: asString(r.updatedBy) };
}

export function normalizeBillingConfig(raw: unknown): BillingConfig {
  if (!raw || typeof raw !== "object") return { ...DEFAULT_BILLING_CONFIG };
  const r = raw as Record<string, unknown>;
  const plansRaw = (r.plans && typeof r.plans === "object" ? r.plans : {}) as Record<string, unknown>;
  const plan = (key: BillingPeriod): BillingPlanConfig => {
    const p = (plansRaw[key] && typeof plansRaw[key] === "object" ? plansRaw[key] : {}) as Record<string, unknown>;
    const def = DEFAULT_BILLING_CONFIG.plans[key];
    const asNum = (v: unknown) => typeof v === "number" && Number.isFinite(v) ? v : null;
    const price = asNum(p.price);
    return { label: typeof p.label === "string" && p.label.trim() ? p.label.trim() : def.label, months: typeof p.months === "number" && p.months > 0 ? p.months : def.months, price, active: typeof p.active === "boolean" ? p.active : def.active, basicPrice: asNum(p.basicPrice) ?? price, premiumPrice: asNum(p.premiumPrice) ?? price };
  };
  return { currency: typeof r.currency === "string" && r.currency.trim() ? r.currency.trim() : "COP", trialDaysDefault: typeof r.trialDaysDefault === "number" && r.trialDaysDefault >= 0 ? r.trialDaysDefault : 14, graceDaysDefault: typeof r.graceDaysDefault === "number" && r.graceDaysDefault >= 0 ? r.graceDaysDefault : 15, plans: { monthly: plan("monthly"), quarterly: plan("quarterly"), annual: plan("annual") }, updatedAt: parseIsoDate(r.updatedAt)?.toISOString(), updatedBy: typeof r.updatedBy === "string" ? r.updatedBy : undefined };
}

export function planPriceForTier(config: BillingConfig, period: BillingPeriod, tier: PlanTier): number | null {
  const p = config.plans[period];
  const byTier = tier === "basic" ? p.basicPrice : p.premiumPrice;
  return byTier ?? p.price;
}

export interface EffectiveBillingState { effectiveStatus: BillingStatus; daysRemaining: number | null; blocksOperations: boolean; showPublicUnavailable: boolean; }

export function computeEffectiveState(sub: TenantSubscription, config: BillingConfig, now = new Date()): EffectiveBillingState {
  if (sub.status === "free") return { effectiveStatus: "free", daysRemaining: null, blocksOperations: false, showPublicUnavailable: false };
  if (sub.status === "blocked") return { effectiveStatus: "blocked", daysRemaining: 0, blocksOperations: true, showPublicUnavailable: true };
  const graceDays = config.graceDaysDefault ?? 15;
  const checkExpiry = (endIso: string | null, base: BillingStatus): EffectiveBillingState | null => {
    const end = parseIsoDate(endIso);
    if (!end) return null;
    const msLeft = end.getTime() - now.getTime();
    const daysRemaining = Math.ceil(msLeft / 86_400_000);
    if (msLeft >= 0) return { effectiveStatus: sub.status === "grace" ? "grace" : base, daysRemaining, blocksOperations: false, showPublicUnavailable: false };
    const graceEnd = addDays(end, graceDays);
    if (now.getTime() <= graceEnd.getTime()) return { effectiveStatus: "grace", daysRemaining: Math.ceil((graceEnd.getTime() - now.getTime()) / 86_400_000), blocksOperations: false, showPublicUnavailable: false };
    return { effectiveStatus: "blocked", daysRemaining: 0, blocksOperations: true, showPublicUnavailable: true };
  };
  if (sub.status === "trialing") return checkExpiry(sub.trialEndsAt, "trialing") ?? { effectiveStatus: "trialing", daysRemaining: null, blocksOperations: false, showPublicUnavailable: false };
  if (sub.status === "active") return checkExpiry(sub.activeUntil, "active") ?? { effectiveStatus: "active", daysRemaining: null, blocksOperations: false, showPublicUnavailable: false };
  if (sub.status === "grace") {
    const graceEnd = parseIsoDate(sub.graceEndsAt);
    if (graceEnd) { const daysRemaining = Math.ceil((graceEnd.getTime() - now.getTime()) / 86_400_000); if (daysRemaining >= 0) return { effectiveStatus: "grace", daysRemaining, blocksOperations: false, showPublicUnavailable: false }; }
    return { effectiveStatus: "blocked", daysRemaining: 0, blocksOperations: true, showPublicUnavailable: true };
  }
  return { effectiveStatus: "active", daysRemaining: null, blocksOperations: false, showPublicUnavailable: false };
}

export function buildSubscriptionForAction(input: { action: "trial"|"activate"|"free"|"grace"|"block"|"unblock"; current: TenantSubscription; config: BillingConfig; trialDays?: number; trialEndsAt?: string | null; period?: BillingPeriod; tier?: PlanTier; activeUntil?: string | null; startAt?: string | null; reason?: string | null; note?: string | null; price?: number | null; }): TenantSubscription {
  const now = new Date();
  const start = input.startAt ? new Date(input.startAt) : now;
  const base: TenantSubscription = { ...input.current, reason: input.reason ?? null, note: input.note ?? null, currency: input.config.currency };
  switch (input.action) {
    case "trial": { const days = input.trialDays ?? input.config.trialDaysDefault; const end = input.trialEndsAt ? new Date(input.trialEndsAt) : addDays(start, days); return { ...base, status: "trialing", plan: null, tier: input.tier ?? base.tier ?? "premium", trialEndsAt: end.toISOString(), activeUntil: null, graceEndsAt: null, blockedAt: null, price: null }; }
    case "activate": { const period = input.period ?? "monthly"; const tier = input.tier ?? base.tier ?? "premium"; const end = input.activeUntil ? new Date(input.activeUntil) : addMonths(start, BILLING_PERIOD_MONTHS[period]); return { ...base, status: "active", plan: period, tier, trialEndsAt: null, activeUntil: end.toISOString(), graceEndsAt: null, blockedAt: null, price: input.price ?? planPriceForTier(input.config, period, tier) }; }
    case "free": return { ...base, status: "free", plan: "free", tier: input.tier ?? base.tier ?? "premium", trialEndsAt: null, activeUntil: null, graceEndsAt: null, blockedAt: null, price: 0 };
    case "grace": return { ...base, status: "grace", graceEndsAt: addDays(now, input.config.graceDaysDefault).toISOString(), blockedAt: null };
    case "block": return { ...base, status: "blocked", blockedAt: now.toISOString(), graceEndsAt: null };
    case "unblock": return { ...base, status: "active", blockedAt: null, graceEndsAt: null, reason: null };
  }
}

export interface AppVersionConfig {
  latestBuildNumber: number;
  minSupportedBuildNumber: number;
  latestVersion: string;
  downloadUrl: string;
  forceMessage: string;
  optionalMessage: string;
  updatedAt?: string;
  updatedBy?: string;
}

export const DEFAULT_APP_VERSION_CONFIG: AppVersionConfig = {
  latestBuildNumber: 1,
  minSupportedBuildNumber: 1,
  latestVersion: '1.0.0',
  downloadUrl: '',
  forceMessage: 'Esta versión ya no es compatible. Actualiza para continuar.',
  optionalMessage: 'Hay una nueva versión disponible.',
};

export function normalizeAppVersionConfig(raw: unknown): AppVersionConfig {
  if (!raw || typeof raw !== 'object') return { ...DEFAULT_APP_VERSION_CONFIG };
  const r = raw as Record<string, unknown>;
  const asInt = (v: unknown, d: number) => typeof v === 'number' && Number.isFinite(v) ? Math.max(0, Math.floor(v)) : (typeof v === 'string' && v.trim() ? Math.max(0, Math.floor(Number(v) || d)) : d);
  const asStr = (v: unknown, d: string) => typeof v === 'string' && v.trim() ? v.trim() : d;
  const latest = asInt(r.latestBuildNumber, 1);
  const min = Math.min(asInt(r.minSupportedBuildNumber, 1), latest);
  return {
    latestBuildNumber: latest,
    minSupportedBuildNumber: min,
    latestVersion: asStr(r.latestVersion, DEFAULT_APP_VERSION_CONFIG.latestVersion),
    downloadUrl: asStr(r.downloadUrl, ''),
    forceMessage: asStr(r.forceMessage, DEFAULT_APP_VERSION_CONFIG.forceMessage),
    optionalMessage: asStr(r.optionalMessage, DEFAULT_APP_VERSION_CONFIG.optionalMessage),
    updatedAt: typeof r.updatedAt === 'string' ? r.updatedAt : undefined,
    updatedBy: typeof r.updatedBy === 'string' ? r.updatedBy : undefined,
  };
}
