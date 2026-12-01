import { NextResponse } from "next/server";
import { requireInternalAdmin } from "@/lib/internal-admin-auth";
import { listBillingAudit } from "@/lib/billing-server";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await requireInternalAdmin(request);
  if (auth.error) return auth.error;
  const url = new URL(request.url);
  const limit = Math.min(200, Math.max(1, Number(url.searchParams.get("limit") ?? 100)));
  return NextResponse.json({ entries: await listBillingAudit(limit) }, { headers: { "Cache-Control": "no-store" } });
}
