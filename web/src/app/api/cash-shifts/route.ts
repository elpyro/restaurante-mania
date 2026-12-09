import { NextResponse } from "next/server";

import { getCurrentCashShift, listCashShifts } from "@/lib/cash-shifts";
import { CASH_SHIFT_ROLES, requireApiRole } from "@/lib/api-auth";
import { resolveTenantFromRequest } from "@/lib/tenants";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const NO_STORE = { "Cache-Control": "no-store" } as const;

export async function GET(request: Request) {
  const tenantId = resolveTenantFromRequest(request);
  const auth = await requireApiRole(request, tenantId, CASH_SHIFT_ROLES);
  if (auth.error) return auth.error;

  const url = new URL(request.url);
  const limitRaw = url.searchParams.get("limit");
  const recentOnly = url.searchParams.get("recent") === "1";
  const limit = limitRaw ? Math.max(1, Math.min(100, Number(limitRaw) || 20)) : undefined;

  const currentShift = await getCurrentCashShift(tenantId);
  const shifts = await listCashShifts(tenantId, recentOnly || limit ? { recent: true, limit: limit ?? 20 } : undefined);

  return NextResponse.json(
    { tenantId, currentShift, shifts },
    { headers: NO_STORE },
  );
}
