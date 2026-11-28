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
  const [currentShift, shifts] = await Promise.all([
    getCurrentCashShift(tenantId),
    listCashShifts(tenantId),
  ]);
  return NextResponse.json(
    { tenantId, currentShift, shifts },
    { headers: NO_STORE },
  );
}
