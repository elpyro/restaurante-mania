import { NextResponse } from "next/server";
import { AdminUnavailableError, verifyAdminIdToken } from "@/lib/firebase/admin";

const NO_STORE = { "Cache-Control": "no-store" } as const;
const err = (message: string, status: number) => NextResponse.json({ error: message }, { status, headers: NO_STORE });

export async function requireInternalAdmin(request: Request) {
  const authorization = request.headers.get("authorization") ?? "";
  const match = /^Bearer\s+(\S+)$/i.exec(authorization);
  if (!match) return { error: err("Se requiere Authorization: Bearer <idToken>.", 401) };
  try {
    const identity = await verifyAdminIdToken(match[1]!);
    const email = identity.email?.trim().toLowerCase();
    const allow = (process.env.BILLING_ADMIN_EMAILS ?? "").split(",").map((v) => v.trim().toLowerCase()).filter(Boolean);
    if (!email || allow.length === 0 || !allow.includes(email)) return { error: err("No autorizado.", 403) };
    return { identity: { ...identity, email } };
  } catch (e) {
    if (e instanceof AdminUnavailableError) return { error: err("Verificación no disponible.", 503) };
    return { error: err("Token inválido o expirado.", 401) };
  }
}
