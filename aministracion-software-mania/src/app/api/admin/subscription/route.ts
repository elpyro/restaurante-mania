import { NextResponse } from "next/server";
import { requireInternalAdmin } from "@/lib/internal-admin-auth";
import { getBillingConfig, getTenantSubscription, setTenantSubscription } from "@/lib/billing-server";
import { buildSubscriptionForAction, type BillingPeriod, type PlanTier } from "@/lib/billing";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";
const NO_STORE = { "Cache-Control": "no-store" } as const;

export async function POST(request: Request) {
  const auth = await requireInternalAdmin(request);
  if (auth.error) return auth.error;
  const body = await request.json().catch(() => null);
  if (!body || typeof body !== "object") return NextResponse.json({ error: "Cuerpo inválido." }, { status: 400, headers: NO_STORE });
  const input = body as Record<string, unknown>;
  const tenantId = typeof input.tenantId === "string" ? input.tenantId.trim().toLowerCase() : "";
  if (!/^[a-z0-9][a-z0-9_-]{0,63}$/.test(tenantId)) return NextResponse.json({ error: "tenantId inválido." }, { status: 400, headers: NO_STORE });
  const action = String(input.action ?? "");
  const allowed = ["trial", "activate", "free", "grace", "block", "unblock"] as const;
  if (!allowed.includes(action as any)) return NextResponse.json({ error: "Acción inválida." }, { status: 400, headers: NO_STORE });

  const config = await getBillingConfig();
  const current = await getTenantSubscription(tenantId);
  const period = ["monthly", "quarterly", "annual"].includes(String(input.period)) ? (String(input.period) as BillingPeriod) : undefined;
  const tier = ["basic", "premium"].includes(String(input.tier)) ? (String(input.tier) as PlanTier) : undefined;
  const next = buildSubscriptionForAction({
    action: action as any, current, config,
    trialDays: typeof input.trialDays === "number" ? input.trialDays : undefined,
    trialEndsAt: typeof input.trialEndsAt === "string" ? input.trialEndsAt : null,
    period,
    tier,
    activeUntil: typeof input.activeUntil === "string" ? input.activeUntil : null,
    startAt: typeof input.startAt === "string" ? input.startAt : null,
    reason: typeof input.reason === "string" ? input.reason : null,
    note: typeof input.note === "string" ? input.note : null,
    price: typeof input.price === "number" ? input.price : null,
  });
  const saved = await setTenantSubscription(tenantId, next, { uid: auth.identity.uid, email: auth.identity.email }, { action: `subscription_${action}`, reason: typeof input.reason === "string" ? input.reason : null, note: typeof input.note === "string" ? input.note : null });
  return NextResponse.json({ tenantId, subscription: saved }, { headers: NO_STORE });
}
