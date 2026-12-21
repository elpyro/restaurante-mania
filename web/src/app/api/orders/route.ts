import { NextResponse } from "next/server";
import type { Transaction } from "firebase-admin/firestore";
import { createOrder, getOrderById, listOrders, OrderValidationError } from "@/lib/orders";
import { isFirestoreConfigured, runQuery, tenantPath } from "@/lib/firebase/rest";
import type { Order, OrderStatus, PaymentMethod, PaymentStatus } from "@/lib/types";
import { ORDER_READ_ROLES, requireApiRole } from "@/lib/api-auth";
import { AdminUnavailableError, getAdminFirestore } from "@/lib/firebase/admin";
import {
  checkRateLimit,
  rateLimitKey,
  rateLimitResponse,
} from "@/lib/rate-limit";
import { resolveTenantFromRequest } from "@/lib/tenants";
import { getTenantBillingBlock } from "@/lib/billing-server";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const NO_STORE = { "Cache-Control": "no-store" } as const;
const ORDER_CREATE_LIMIT = { limit: 5, windowMs: 10 * 60_000 };
const ORDER_CREATE_BURST_LIMIT = { limit: 2, windowMs: 60_000 };
const IDEMPOTENCY_TTL_MS = 24 * 60 * 60_000;
const MIN_FORM_FILL_MS = 2_000;

type IdempotencyRecord = {
  orderId?: string;
  status?: "pending" | "completed";
  createdAt?: string;
  expiresAt?: number;
};

function asRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === "object"
    ? (value as Record<string, unknown>)
    : null;
}

function readHoneypot(body: Record<string, unknown>): string {
  const value = body.company ?? body.website ?? body.hp;
  return typeof value === "string" ? value.trim() : "";
}

function readFormStartedAt(body: Record<string, unknown>): number | null {
  const raw = body.formStartedAt;
  const value =
    typeof raw === "number"
      ? raw
      : typeof raw === "string" && raw.trim()
        ? Number(raw)
        : NaN;
  if (!Number.isFinite(value) || value <= 0) return null;
  return value;
}

function readIdempotencyKey(request: Request, body: Record<string, unknown>): string | null {
  const header = request.headers.get("idempotency-key")?.trim();
  const raw =
    header ||
    (typeof body.idempotencyKey === "string" ? body.idempotencyKey.trim() : "");
  if (!raw) return null;
  if (!/^[A-Za-z0-9_-]{8,128}$/.test(raw)) return null;
  return raw;
}

function idempotencyDocId(key: string): string {
  return encodeURIComponent(key).replace(/%/g, "_").slice(0, 150);
}

async function reserveIdempotencyKey(
  tenantId: string,
  key: string,
): Promise<{ state: "reserved" } | { state: "duplicate"; record: IdempotencyRecord }> {
  const db = await getAdminFirestore();
  const ref = db.collection("tenants").doc(tenantId).collection("_idempotency").doc(idempotencyDocId(key));
  return db.runTransaction(async (tx: Transaction) => {
    const snap = await tx.get(ref);
    const data = snap.exists ? (snap.data() as IdempotencyRecord) : undefined;
    if (data && (typeof data.expiresAt !== "number" || data.expiresAt > Date.now())) {
      return { state: "duplicate" as const, record: data };
    }
    const nowIso = new Date().toISOString();
    tx.set(ref, {
      key,
      status: "pending",
      createdAt: nowIso,
      expiresAt: Date.now() + IDEMPOTENCY_TTL_MS,
      updatedAt: nowIso,
    });
    return { state: "reserved" as const };
  });
}

async function completeIdempotencyKey(
  tenantId: string,
  key: string,
  orderId: string,
): Promise<void> {
  try {
    const db = await getAdminFirestore();
    const ref = db.collection("tenants").doc(tenantId).collection("_idempotency").doc(idempotencyDocId(key));
    await ref.set(
      {
        status: "completed",
        orderId,
        updatedAt: new Date().toISOString(),
        expiresAt: Date.now() + IDEMPOTENCY_TTL_MS,
      },
      { merge: true },
    );
  } catch (error) {
    console.warn("[api/orders] No se pudo guardar idempotencia:", error);
  }
}

async function clearPendingIdempotencyKey(
  tenantId: string,
  key: string,
): Promise<void> {
  try {
    const db = await getAdminFirestore();
    const ref = db.collection("tenants").doc(tenantId).collection("_idempotency").doc(idempotencyDocId(key));
    const snap = await ref.get();
    const data = snap.data() as IdempotencyRecord | undefined;
    if (data?.status === "pending" && !data.orderId) {
      await ref.delete();
    }
  } catch (error) {
    console.warn("[api/orders] No se pudo limpiar idempotencia:", error);
  }
}

function mapOrderDocLite(doc: { id: string; data: Record<string, unknown> }): Order {
  const d = doc.data;
  const items = Array.isArray(d.items)
    ? d.items
        .filter((entry): entry is Record<string, unknown> => Boolean(entry) && typeof entry === "object")
        .map((entry) => {
          const rawSelected = Array.isArray(entry.selectedOptions)
            ? (entry.selectedOptions as unknown[])
                .filter((o): o is Record<string, unknown> => Boolean(o) && typeof o === "object")
                .map((o) => ({
                  groupId: String(o.groupId ?? ""),
                  groupName: String(o.groupName ?? ""),
                  optionId: String(o.optionId ?? ""),
                  optionName: String(o.optionName ?? ""),
                  priceDelta: Number(o.priceDelta ?? 0) || 0,
                }))
                .filter((o) => o.groupId && o.optionId && o.optionName)
            : [];
          return {
            menuItemId: String(entry.menuItemId ?? ""),
            name: String(entry.name ?? ""),
            price: Number(entry.price ?? 0),
            quantity: Number(entry.quantity ?? 0),
            emoji: String(entry.emoji ?? ""),
            imageUrl: String(entry.imageUrl ?? ""),
            ...(rawSelected.length > 0 ? { selectedOptions: rawSelected } : {}),
          };
        })
    : [];
  return {
    id: String(d.id ?? doc.id),
    code: String(d.code ?? ""),
    customerName: String(d.customerName ?? ""),
    customerPhone: String(d.customerPhone ?? ""),
    deliveryAddress: String(d.deliveryAddress ?? ""),
    type: String(d.type ?? "pickup") as Order["type"],
    tableNumber: typeof d.tableNumber === "number" && Number.isFinite(d.tableNumber) ? Math.trunc(d.tableNumber) : null,
    items,
    subtotal: Number(d.subtotal ?? 0),
    tax: Number(d.tax ?? 0),
    total: Number(d.total ?? 0),
    status: String(d.status ?? "pending") as OrderStatus,
    paymentStatus: String(d.paymentStatus ?? "pending") as PaymentStatus,
    paymentMethod: String(d.paymentMethod ?? "cash") as PaymentMethod,
    notes: String(d.notes ?? ""),
    createdAt: String(d.createdAt ?? new Date().toISOString()),
    updatedAt: String(d.updatedAt ?? d.createdAt ?? new Date().toISOString()),
    ...(typeof d.paidAt === "string" && d.paidAt ? { paidAt: d.paidAt } : {}),
    source: d.source === "app" ? "app" : "web",
    ...(typeof d.inventoryDeducted === "boolean" ? { inventoryDeducted: d.inventoryDeducted } : {}),
  };
}

export async function GET(request: Request) {
  const tenantId = resolveTenantFromRequest(request);
  const auth = await requireApiRole(request, tenantId, ORDER_READ_ROLES);
  if (auth.error) return auth.error;

  const url = new URL(request.url);
  const activeOnly = url.searchParams.get("active") === "1";
  const since = url.searchParams.get("since");
  const limitRaw = url.searchParams.get("limit");
  const limit = limitRaw ? Math.max(1, Math.min(500, Number(limitRaw) || 200)) : null;

  // Ruta filtrada: evita leer toda la colecci?n de orders.
  if ((activeOnly || since || limit) && isFirestoreConfigured()) {
    const sinceIso = since && !Number.isNaN(Date.parse(since)) ? new Date(since).toISOString() : null;
    const capped = limit ?? 250;
    try {
      const byShift = sinceIso
        ? await runQuery<Order>(
            tenantPath(tenantId, "orders"),
            {
              where: { fieldFilter: { field: { fieldPath: "createdAt" }, op: "GREATER_THAN_OR_EQUAL", value: { stringValue: sinceIso } } },
              orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
              limit: capped,
            },
            mapOrderDocLite,
            0,
          )
        : [];
      const pendingPay = await runQuery<Order>(
        tenantPath(tenantId, "orders"),
        {
          where: { fieldFilter: { field: { fieldPath: "paymentStatus" }, op: "EQUAL", value: { stringValue: "pending" } } },
          orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
          limit: Math.min(capped, 200),
        },
        mapOrderDocLite,
        0,
      ).catch(() => [] as Order[]);
      const paidInShift = sinceIso
        ? await runQuery<Order>(
            tenantPath(tenantId, "orders"),
            {
              where: { fieldFilter: { field: { fieldPath: "paidAt" }, op: "GREATER_THAN_OR_EQUAL", value: { stringValue: sinceIso } } },
              orderBy: [{ field: { fieldPath: "paidAt" }, direction: "DESCENDING" }],
              limit: capped,
            },
            mapOrderDocLite,
            0,
          ).catch(() => [] as Order[])
        : [];

      const merged = new Map<string, Order>();
      for (const o of [...byShift, ...pendingPay, ...paidInShift]) merged.set(o.id, o);
      let orders = [...merged.values()].sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));
      const activeStatuses = new Set(["pending", "confirmed", "preparing", "ready"]);
      orders = orders.filter((order) => {
        const createdAtMs = Date.parse(String(order?.createdAt ?? ""));
        const paidAtMs = Date.parse(String((order as any)?.paidAt ?? ""));
        const inShift = sinceIso ? (Number.isFinite(createdAtMs) && createdAtMs >= Date.parse(sinceIso)) : true;
        const inPaidShift = sinceIso ? (Number.isFinite(paidAtMs) && paidAtMs >= Date.parse(sinceIso)) : false;
        const isPendingPayment = String(order.paymentStatus) === "pending";
        // Para sync operativo: incluir todo el turno (aunque est? delivered/cancelled)
        // + pendientes de pago + cobrados en turno (aunque se hayan creado antes, ej. web).
        const isRelevant = inShift || inPaidShift || isPendingPayment || activeStatuses.has(String(order.status));
        return activeOnly ? isRelevant : (sinceIso ? (inShift || inPaidShift) : true);
      });
      if (limit) orders = orders.slice(0, limit);
      return NextResponse.json({ tenantId, orders }, { headers: NO_STORE });
    } catch (error) {
      console.warn("[api/orders] runQuery filtrado fall?, usando fallback:", error);
    }
  }

  let orders = await listOrders(tenantId);
  if (activeOnly || since || limit) {
    const sinceMs = since ? Date.parse(since) : NaN;
    const activeStatuses = new Set(["pending", "confirmed", "preparing", "ready"]);
    orders = orders.filter((order) => {
      const status = String(order?.status ?? "");
      const paymentStatus = String(order?.paymentStatus ?? "");
      const createdAtMs = Date.parse(String(order?.createdAt ?? ""));
      const paidAtMs = Date.parse(String((order as any)?.paidAt ?? ""));
      const inShift = Number.isFinite(sinceMs) && Number.isFinite(createdAtMs) && createdAtMs >= sinceMs;
      const inPaidShift = Number.isFinite(sinceMs) && Number.isFinite(paidAtMs) && paidAtMs >= sinceMs;
      const isActive = activeStatuses.has(status) || paymentStatus === "pending" || inShift || inPaidShift;
      if (activeOnly) return isActive;
      if (Number.isFinite(sinceMs)) return inShift || inPaidShift;
      return true;
    });
    if (limit) orders = orders.slice(0, limit);
  }

  return NextResponse.json({ tenantId, orders }, { headers: NO_STORE });
}

export async function POST(request: Request) {
  const tenantId = resolveTenantFromRequest(request);

  const billing = await getTenantBillingBlock(tenantId);
  if (billing.blocksOperations) {
    return NextResponse.json(
      { errors: ["La membresía del restaurante está vencida o bloqueada. Activa la suscripción para seguir recibiendo pedidos."] },
      { status: 403, headers: NO_STORE },
    );
  }

  const burst = await checkRateLimit({
    ...ORDER_CREATE_BURST_LIMIT,
    key: rateLimitKey("orders-create-burst", tenantId, request),
  });
  if (!burst.ok) return rateLimitResponse(burst);

  const limit = await checkRateLimit({
    ...ORDER_CREATE_LIMIT,
    key: rateLimitKey("orders-create", tenantId, request),
  });
  if (!limit.ok) return rateLimitResponse(limit);

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json(
      { errors: ["El cuerpo del pedido debe ser JSON válido."] },
      { status: 400, headers: NO_STORE },
    );
  }

  const record = asRecord(body);
  if (!record) {
    return NextResponse.json(
      { errors: ["El cuerpo del pedido es inválido."] },
      { status: 400, headers: NO_STORE },
    );
  }

  if (readHoneypot(record)) {
    return NextResponse.json(
      { errors: ["No se pudo validar el pedido."] },
      { status: 400, headers: NO_STORE },
    );
  }

  const startedAt = readFormStartedAt(record);
  if (startedAt !== null) {
    const elapsed = Date.now() - startedAt;
    if (elapsed >= 0 && elapsed < MIN_FORM_FILL_MS) {
      return NextResponse.json(
        { errors: ["Por favor revisa tu pedido e intenta de nuevo."] },
        { status: 400, headers: NO_STORE },
      );
    }
  }

  const idempotencyKey = readIdempotencyKey(request, record);
  if (idempotencyKey) {
    try {
      const reservation = await reserveIdempotencyKey(tenantId, idempotencyKey);
      if (reservation.state === "duplicate") {
        const existingId = reservation.record.orderId;
        if (existingId) {
          const existing = await getOrderById(existingId, tenantId);
          if (existing) {
            return NextResponse.json(
              { order: existing, idempotent: true },
              { status: 200, headers: NO_STORE },
            );
          }
        }
        // Reserva pendiente o huérfana: pedir reintento seguro.
        return NextResponse.json(
          {
            error: "El pedido anterior aún se está procesando. Intenta de nuevo en unos segundos.",
          },
          { status: 409, headers: NO_STORE },
        );
      }
    } catch (error) {
      if (error instanceof AdminUnavailableError) {
        // Sin Admin no hay idempotencia durable; continuamos con el resto de controles.
      } else {
        console.warn("[api/orders] Idempotencia no disponible:", error);
      }
    }
  }

  const { company, website, hp, formStartedAt, idempotencyKey: _ik, ...orderPayload } = record;

  try {
    const order = await createOrder(orderPayload, tenantId);
    if (idempotencyKey) {
      await completeIdempotencyKey(tenantId, idempotencyKey, order.id);
    }
    return NextResponse.json({ order }, { status: 201, headers: NO_STORE });
  } catch (error) {
    if (idempotencyKey) {
      await clearPendingIdempotencyKey(tenantId, idempotencyKey);
    }
    if (error instanceof OrderValidationError) {
      return NextResponse.json(
        { errors: error.errors, insufficientItems: error.insufficientItems },
        { status: 400, headers: NO_STORE },
      );
    }
    console.error("[api/orders] Error creando pedido:", error);
    return NextResponse.json(
      { error: "No se pudo crear el pedido." },
      { status: 500, headers: NO_STORE },
    );
  }
}
