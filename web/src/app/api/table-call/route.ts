import { NextResponse } from "next/server";
import { FieldValue } from "firebase-admin/firestore";
import { getRestaurantConfig } from "@/lib/restaurant-config";
import { checkRateLimit, rateLimitKey, rateLimitResponse } from "@/lib/rate-limit";
import { resolveTenantFromRequest } from "@/lib/tenants";
import { getTenantBillingBlock } from "@/lib/billing-server";
import { AdminUnavailableError, getAdminFirestore } from "@/lib/firebase/admin";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const NO_STORE = { "Cache-Control": "no-store" } as const;
const TABLE_CALL_TTL_MS = 90 * 60 * 1000;
const TABLE_CALL_LIMIT = { limit: 1, windowMs: 2 * 60_000 };
const TABLE_CALL_BURST_LIMIT = { limit: 2, windowMs: 30_000 };
const FUTURE_SKEW_MS = 2 * 60_000;

function asRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === "object" ? (value as Record<string, unknown>) : null;
}

function readMesa(value: unknown): number | null {
  const n = typeof value === "number" ? value : typeof value === "string" ? Number(value.trim()) : NaN;
  if (!Number.isInteger(n) || n < 1 || n > 200) return null;
  return n;
}

function readCreatedAt(value: unknown): Date | null {
  if (typeof value !== "string" || !value.trim()) return null;
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return null;
  return d;
}

export async function POST(request: Request) {
  const tenantId = resolveTenantFromRequest(request);

  const billing = await getTenantBillingBlock(tenantId);
  if (billing.blocksOperations) {
    return NextResponse.json(
      { error: "La membresía del restaurante está vencida o bloqueada." },
      { status: 403, headers: NO_STORE },
    );
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json(
      { error: "El cuerpo de la solicitud debe ser JSON válido." },
      { status: 400, headers: NO_STORE },
    );
  }

  const record = asRecord(body);
  if (!record) {
    return NextResponse.json(
      { error: "Solicitud inválida." },
      { status: 400, headers: NO_STORE },
    );
  }

  const mesa = readMesa(record.mesa);
  if (mesa === null) {
    return NextResponse.json(
      { error: "Número de mesa inválido." },
      { status: 400, headers: NO_STORE },
    );
  }

  const createdAt = readCreatedAt(record.createdAt);
  if (!createdAt) {
    return NextResponse.json(
      { error: "La sesión de mesa no es válida. Vuelve a escanear el QR." },
      { status: 400, headers: NO_STORE },
    );
  }

  const ageMs = Date.now() - createdAt.getTime();
  if (ageMs < -FUTURE_SKEW_MS || ageMs > TABLE_CALL_TTL_MS) {
    return NextResponse.json(
      { error: "La sesión de mesa expiró. Vuelve a escanear el QR de tu mesa." },
      { status: 410, headers: NO_STORE },
    );
  }

  const { config } = await getRestaurantConfig(tenantId);
  if (!config.deliveryOptions.table) {
    return NextResponse.json(
      { error: "El servicio en mesa no está disponible." },
      { status: 400, headers: NO_STORE },
    );
  }
  if (config.tableCount < 1 || mesa > config.tableCount) {
    return NextResponse.json(
      { error: "La mesa indicada no está disponible." },
      { status: 400, headers: NO_STORE },
    );
  }

  const burst = await checkRateLimit({
    ...TABLE_CALL_BURST_LIMIT,
    key: rateLimitKey(`table-call-burst-m${mesa}`, tenantId, request),
  });
  if (!burst.ok) {
    return rateLimitResponse(burst, "Ya se envió una notificación. Espera un momento e intenta de nuevo.");
  }

  const limit = await checkRateLimit({
    ...TABLE_CALL_LIMIT,
    key: rateLimitKey(`table-call-m${mesa}`, tenantId, request),
  });
  if (!limit.ok) {
    return rateLimitResponse(limit, "Ya se envió una notificación. Espera un momento e intenta de nuevo.");
  }

  try {
    const db = await getAdminFirestore();
    await db.collection("tenants").doc(tenantId).collection("tableCalls").add({
      tenantId,
      tableNumber: mesa,
      sessionCreatedAt: createdAt.toISOString(),
      requestedAt: FieldValue.serverTimestamp(),
      source: "web",
      status: "requested",
    });
  } catch (error) {
    if (error instanceof AdminUnavailableError) {
      return NextResponse.json(
        { error: "El servicio no está disponible en este momento." },
        { status: 503, headers: NO_STORE },
      );
    }
    console.error("[api/table-call] Error creando llamada de mesero:", error);
    return NextResponse.json(
      { error: "No se pudo llamar al mesero. Intenta de nuevo." },
      { status: 500, headers: NO_STORE },
    );
  }

  return NextResponse.json({ ok: true, mesa }, { status: 201, headers: NO_STORE });
}
