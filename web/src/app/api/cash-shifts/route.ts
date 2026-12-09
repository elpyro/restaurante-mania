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
  const limit = limitRaw ? Math.max(1, Math.min(100, Number(limitRaw) || 20)) : null;

  const currentShift = await getCurrentCashShift(tenantId);
  let shifts = await listCashShifts(tenantId);
  if (recentOnly || limit) {
    const capped = limit ?? 20;
    const closed = shifts.filter((shift) => shift.status === "closed").slice(0, capped);
    const open = shifts.find((shift) => shift.status === "open");
    const map = new Map<string, (typeof shifts)[number]>();
    if (open) map.set(open.id, open);
    if (currentShift) map.set(currentShift.id, currentShift);
    for (const shift of closed) map.set(shift.id, shift);
    shifts = [...map.values()].sort((a, b) => Date.parse(b.openedAt) - Date.parse(a.openedAt));
  }

  return NextResponse.json(
    { tenantId, currentShift, shifts },
    { headers: NO_STORE },
  );
}
