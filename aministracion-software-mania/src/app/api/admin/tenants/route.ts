import { NextResponse } from "next/server";
import { requireInternalAdmin } from "@/lib/internal-admin-auth";
import { listTenantBillingRecords } from "@/lib/billing-server";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireInternalAdmin(request);
  if (auth.error) return auth.error;
  return NextResponse.json({ tenants: await listTenantBillingRecords() }, { headers: { "Cache-Control": "no-store" } });
}
