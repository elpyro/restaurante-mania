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
}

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

export function normalizeTier(raw: unknown): PlanTier {
  return raw === "basic" ? "basic" : "premium";
}

export function hasInventoryFeature(sub: Pick<TenantSubscription, "tier"> | null | undefined): boolean {
  return normalizeTier(sub?.tier) === "premium";
}

export interface EffectiveBillingState {
  effectiveStatus: BillingStatus;
  daysRemaining: number | null;
  blocksOperations: boolean;
}

export function parseIsoDate(value: unknown): Date | null {
  if (typeof value !== "string" || !value.trim()) return null;
  const d = new Date(value);
  return Number.isNaN(d.getTime()) ? null : d;
}

function addDays(date: Date, days: number): Date {
  const d = new Date(date);
  d.setDate(d.getDate() + days);
  return d;
}

export function legacyActiveSubscription(): TenantSubscription {
  return {
    status: "active", plan: null, tier: "premium", trialEndsAt: null, activeUntil: null,
    graceEndsAt: null, blockedAt: null, reason: null, note: null, price: null, currency: "COP",
  };
}

export function normalizeSubscription(raw: unknown): TenantSubscription {
  if (!raw || typeof raw !== "object") return legacyActiveSubscription();
  const r = raw as Record<string, unknown>;
  const status = (["trialing","active","grace","blocked","free"] as const).includes(r.status as BillingStatus)
    ? (r.status as BillingStatus) : "active";
  const plan = r.plan === "monthly" || r.plan === "quarterly" || r.plan === "annual" || r.plan === "free" || r.plan === null
    ? (r.plan as TenantSubscription["plan"]) : null;
  const asIso = (v: unknown) => parseIsoDate(v)?.toISOString() ?? null;
  const asString = (v: unknown) => typeof v === "string" && v.trim() ? v.trim() : null;
  const asNumber = (v: unknown) => typeof v === "number" && Number.isFinite(v) ? v : null;
  return {
    status, plan, tier: normalizeTier(r.tier), trialEndsAt: asIso(r.trialEndsAt), activeUntil: asIso(r.activeUntil),
    graceEndsAt: asIso(r.graceEndsAt), blockedAt: asIso(r.blockedAt), reason: asString(r.reason),
    note: asString(r.note), price: asNumber(r.price), currency: asString(r.currency) ?? "COP",
  };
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
    return {
      label: typeof p.label === "string" && p.label.trim() ? p.label.trim() : def.label,
      months: typeof p.months === "number" && p.months > 0 ? p.months : def.months,
      price,
      active: typeof p.active === "boolean" ? p.active : def.active,
      basicPrice: asNum(p.basicPrice) ?? price,
      premiumPrice: asNum(p.premiumPrice) ?? price,
    };
  };
  return {
    currency: typeof r.currency === "string" && r.currency.trim() ? r.currency.trim() : "COP",
    trialDaysDefault: typeof r.trialDaysDefault === "number" && r.trialDaysDefault >= 0 ? r.trialDaysDefault : 14,
    graceDaysDefault: typeof r.graceDaysDefault === "number" && r.graceDaysDefault >= 0 ? r.graceDaysDefault : 15,
    plans: { monthly: plan("monthly"), quarterly: plan("quarterly"), annual: plan("annual") },
  };
}

export function planPriceForTier(config: BillingConfig, period: BillingPeriod, tier: PlanTier): number | null {
  const p = config.plans[period];
  const byTier = tier === "basic" ? p.basicPrice : p.premiumPrice;
  return byTier ?? p.price;
}

export function computeEffectiveState(sub: TenantSubscription, config: BillingConfig, now = new Date()): EffectiveBillingState {
  if (sub.status === "free") return { effectiveStatus: "free", daysRemaining: null, blocksOperations: false };
  if (sub.status === "blocked") return { effectiveStatus: "blocked", daysRemaining: 0, blocksOperations: true };
  const graceDays = config.graceDaysDefault ?? 15;
  const checkExpiry = (endIso: string | null, base: BillingStatus): EffectiveBillingState | null => {
    const end = parseIsoDate(endIso);
    if (!end) return null;
    const msLeft = end.getTime() - now.getTime();
    const daysRemaining = Math.ceil(msLeft / 86_400_000);
    if (msLeft >= 0) return { effectiveStatus: sub.status === "grace" ? "grace" : base, daysRemaining, blocksOperations: false };
    const graceEnd = addDays(end, graceDays);
    if (now.getTime() <= graceEnd.getTime()) {
      return { effectiveStatus: "grace", daysRemaining: Math.ceil((graceEnd.getTime() - now.getTime()) / 86_400_000), blocksOperations: false };
    }
    return { effectiveStatus: "blocked", daysRemaining: 0, blocksOperations: true };
  };
  if (sub.status === "trialing") return checkExpiry(sub.trialEndsAt, "trialing") ?? { effectiveStatus: "trialing", daysRemaining: null, blocksOperations: false };
  if (sub.status === "active") return checkExpiry(sub.activeUntil, "active") ?? { effectiveStatus: "active", daysRemaining: null, blocksOperations: false };
  if (sub.status === "grace") {
    const graceEnd = parseIsoDate(sub.graceEndsAt);
    if (graceEnd) {
      const daysRemaining = Math.ceil((graceEnd.getTime() - now.getTime()) / 86_400_000);
      if (daysRemaining >= 0) return { effectiveStatus: "grace", daysRemaining, blocksOperations: false };
    }
    return { effectiveStatus: "blocked", daysRemaining: 0, blocksOperations: true };
  }
  return { effectiveStatus: "active", daysRemaining: null, blocksOperations: false };
}
