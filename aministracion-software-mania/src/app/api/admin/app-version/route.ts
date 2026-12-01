import { NextResponse } from "next/server";
import { requireInternalAdmin } from "@/lib/internal-admin-auth";
import { getAppVersionConfig, setAppVersionConfig } from "@/lib/billing-server";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";
const NO_STORE = { "Cache-Control": "no-store" } as const;

export async function GET(request: Request) {
  const auth = await requireInternalAdmin(request);
  if (auth.error) return auth.error;
  return NextResponse.json({ config: await getAppVersionConfig() }, { headers: NO_STORE });
}

export async function PATCH(request: Request) {
  const auth = await requireInternalAdmin(request);
  if (auth.error) return auth.error;
  const body = await request.json().catch(() => null);
  if (!body || typeof body !== "object") {
    return NextResponse.json({ error: "Cuerpo inválido." }, { status: 400, headers: NO_STORE });
  }
  const config = await setAppVersionConfig(body as any, { uid: auth.identity.uid, email: auth.identity.email });
  return NextResponse.json({ config }, { headers: NO_STORE });
}
