import { randomBytes } from "node:crypto";

import { setGlobalOptions } from "firebase-functions/v2";
import {
  HttpsError,
  onCall,
  onRequest,
  type CallableRequest,
} from "firebase-functions/v2/https";
import {
  onDocumentCreated,
  onDocumentUpdated,
  onDocumentWritten,
} from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { logger } from "firebase-functions";
import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getMessaging } from "firebase-admin/messaging";
import {
  FieldValue,
  Timestamp,
  getFirestore,
  type Transaction,
} from "firebase-admin/firestore";

import {
  buildOrderCode,
  canTransition,
  computeTotals,
  dayKey,
  deriveMenuItemStatus,
  isValidCustomerName,
  isValidOrderType,
  isValidPaymentMethod,
  isValidPhone,
  isValidQuantity,
  isValidTableNumber,
  MAX_TABLE_NUMBER,
  type OrderStatus,
  type PricedLine,
  type RecipeLine,
} from "./domain";

setGlobalOptions({ region: "us-central1", maxInstances: 20 });
initializeApp();

const db = getFirestore();

// =============================================================================
// Multi-tenant
// =============================================================================

const DEFAULT_TENANT_ID = "mania";
const TENANT_ID_PATTERN = /^[a-z0-9][a-z0-9_-]{0,63}$/;
const USER_ROLES = new Set(["admin", "cashier", "waiter", "cook"]);
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const ORDER_STATUSES: OrderStatus[] = [
  "pending",
  "confirmed",
  "preparing",
  "ready",
  "sent",
  "delivered",
  "cancelled",
];

/** Acepta solo IDs de tenant que puedan usarse como ID de documento. */
function normalizeTenantId(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const tenantId = value.trim().toLowerCase();
  return TENANT_ID_PATTERN.test(tenantId) ? tenantId : null;
}

function resolveTenantId(
  payload: Record<string, unknown>,
  request: CallableRequest,
): string {
  const fromPayload = normalizeTenantId(payload.tenantId);
  if (fromPayload) return fromPayload;
  const fromToken = normalizeTenantId(request.auth?.token.tenantId);
  return fromToken ?? DEFAULT_TENANT_ID;
}

function tenantCollection(tenantId: string, collection: string) {
  return db.collection("tenants").doc(tenantId).collection(collection);
}

function tenantDoc(tenantId: string, collection: string, id: string) {
  return tenantCollection(tenantId, collection).doc(id);
}

// -----------------------------------------------------------------------------
// Billing / suscripciones
// -----------------------------------------------------------------------------

type BillingStatus = "trialing" | "active" | "grace" | "blocked" | "free";

function parseBillingDate(value: unknown): Date | null {
  if (value instanceof Timestamp) return value.toDate();
  if (typeof value === "string" && value.trim()) {
    const d = new Date(value);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  return null;
}

function addDaysDate(date: Date, days: number): Date {
  const n = new Date(date);
  n.setDate(n.getDate() + days);
  return n;
}

async function getBillingGraceDays(): Promise<number> {
  try {
    const snap = await db.collection("platformConfig").doc("billing").get();
    const v = snap.exists ? snap.data()?.graceDaysDefault : undefined;
    return typeof v === "number" && v >= 0 ? v : 15;
  } catch {
    return 15;
  }
}

async function assertTenantBillingOperational(tenantId: string): Promise<void> {
  const [tenantSnap, graceDays] = await Promise.all([
    db.collection("tenants").doc(tenantId).get(),
    getBillingGraceDays(),
  ]);
  const sub = (tenantSnap.exists ? tenantSnap.data()?.subscription : undefined) as
    | Record<string, unknown>
    | undefined;
  if (!sub || typeof sub !== "object") return; // legacy/grandfathered = activo

  const status = sub.status as BillingStatus | undefined;
  const now = new Date();
  if (!status || status === "free") return;
  if (status === "blocked") {
    throw new HttpsError("failed-precondition", "La suscripción del restaurante está bloqueada.");
  }
  if (status === "grace") {
    const graceEnd = parseBillingDate(sub.graceEndsAt);
    if (graceEnd && now <= graceEnd) return;
    throw new HttpsError("failed-precondition", "La suscripción del restaurante está en mora.");
  }
  if (status === "trialing") {
    const end = parseBillingDate(sub.trialEndsAt);
    if (!end) return;
    if (now <= end) return;
    const graceEnd = addDaysDate(end, graceDays);
    if (now <= graceEnd) return;
    throw new HttpsError("failed-precondition", "El periodo de prueba del restaurante venció.");
  }
  if (status === "active") {
    const until = parseBillingDate(sub.activeUntil);
    if (!until) return; // active manual/grandfathered sin fecha
    if (now <= until) return;
    const graceEnd = addDaysDate(until, graceDays);
    if (now <= graceEnd) return;
    throw new HttpsError("failed-precondition", "La suscripción del restaurante está vencida.");
  }
}

async function tenantHasInventoryFeature(tenantId: string): Promise<boolean> {
  try {
    const snap = await db.collection("tenants").doc(tenantId).get();
    const sub = (snap.exists ? snap.data()?.subscription : undefined) as Record<string, unknown> | undefined;
    if (!sub || typeof sub !== "object") return true; // legacy = premium
    const tier = sub.tier;
    return tier !== "basic";
  } catch {
    return true; // fail-open for legacy safety
  }
}

// -----------------------------------------------------------------------------
// Índice global `all_user/{email}`
//
// Es un índice compartido por todos los tenants, así que lo mantiene una Cloud
// Function con Admin SDK: ni la APK ni la web pueden escribir el documento de
// otro correo (reglas de Firestore) y las bajas están prohibidas para clientes.
// -----------------------------------------------------------------------------

interface AllUserMembership {
  tenantId: string;
  role: string;
  uid: string;
  name: string;
  email: string;
}

function normalizeAllUserEmail(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const email = value.trim().toLowerCase();
  return EMAIL_PATTERN.test(email) ? email : null;
}

function readAllUserMemberships(value: unknown): AllUserMembership[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap((entry) => {
    if (!entry || typeof entry !== "object") return [];
    const row = entry as Record<string, unknown>;
    const tenantId =
      typeof row.tenantId === "string" ? row.tenantId.trim() : "";
    if (!tenantId) return [];
    return [
      {
        tenantId,
        role: typeof row.role === "string" ? row.role : "",
        uid: typeof row.uid === "string" ? row.uid : "",
        name: typeof row.name === "string" ? row.name : "",
        email: typeof row.email === "string" ? row.email : "",
      },
    ];
  });
}

/** Conserva el índice aunque ya no tenga memberships si hay push pendiente. */
function hasAllUserPushState(data: Record<string, unknown>): boolean {
  const tokens = data.fcmTokens;
  const deviceIds = data.deviceIds;
  const deviceId = data.deviceId;
  return (
    (!!tokens &&
      typeof tokens === "object" &&
      Object.keys(tokens as Record<string, unknown>).length > 0) ||
    (Array.isArray(deviceIds) && deviceIds.length > 0) ||
    (typeof deviceId === "string" && deviceId.length > 0)
  );
}

/**
 * Aplica una mutación al índice de un correo de forma atómica. Varios tenants
 * (y la web) pueden escribir el mismo documento simultáneamente.
 */
async function mutateAllUser(
  email: string,
  mutate: (memberships: AllUserMembership[]) => AllUserMembership[],
  name?: string,
): Promise<void> {
  const ref = db.collection("all_user").doc(email);
  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const data = (snapshot.exists ? snapshot.data() : undefined) ?? {};
    const memberships = mutate(readAllUserMemberships(data.memberships));
    if (memberships.length === 0 && !snapshot.exists) return;
    if (memberships.length === 0 && !hasAllUserPushState(data)) {
      transaction.delete(ref);
      return;
    }
    transaction.set(
      ref,
      {
        email,
        name: name ?? firstText(data, ["name"]) ?? email,
        memberships,
        updatedAt: new Date().toISOString(),
      },
      { merge: true },
    );
  });
}

/** El rol del tenant gana sobre el claim global para no mezclar instancias. */
async function roleInTenant(
  tenantId: string,
  request: CallableRequest,
): Promise<string | undefined> {
  const uid = request.auth?.uid;
  if (!uid) return undefined;
  const stored = await tenantDoc(tenantId, "users", uid).get();
  const role = stored.data()?.role;
  if (typeof role === "string" && role.length > 0) return role;
  const claimRole = request.auth?.token.role;
  return typeof claimRole === "string" && claimRole.length > 0
    ? claimRole
    : undefined;
}

function readRecipe(value: unknown): RecipeLine[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap((entry) => {
    if (!entry || typeof entry !== "object") return [];
    const row = entry as Record<string, unknown>;
    const ingredientId =
      typeof row.ingredientId === "string" ? row.ingredientId : "";
    const quantity =
      typeof row.quantity === "number" && Number.isFinite(row.quantity)
        ? row.quantity
        : 0;
    return ingredientId.length > 0 && quantity > 0
      ? [{ ingredientId, quantity }]
      : [];
  });
}

function consumptionForLines(
  lines: Array<{ menuItemId?: string; quantity?: number }>,
  menuById: Map<string, Record<string, unknown>>,
): Map<string, number> {
  const consumption = new Map<string, number>();
  for (const line of lines) {
    const menu = menuById.get(line.menuItemId ?? "") ?? {};
    const quantity = typeof line.quantity === "number" ? line.quantity : 0;
    for (const recipe of readRecipe(menu.recipe)) {
      const amount = recipe.quantity * quantity;
      consumption.set(
        recipe.ingredientId,
        (consumption.get(recipe.ingredientId) ?? 0) + amount,
      );
    }
  }
  return consumption;
}

async function loadMenuByIdForTransaction(
  transaction: Transaction,
  tenantId: string,
  menuItemIds: string[],
): Promise<Map<string, Record<string, unknown>>> {
  const snapshots = await Promise.all(
    menuItemIds.map((id) =>
      transaction.get(tenantDoc(tenantId, "menuItems", id)),
    ),
  );
  return new Map(
    snapshots
      .filter((snapshot) => snapshot.exists)
      .map((snapshot) => [
        snapshot.id,
        (snapshot.data() ?? {}) as Record<string, unknown>,
      ]),
  );
}

// =============================================================================
// Notificaciones push
//
// Los mensajes son `data`-only: la APK decide si muestra y suena el aviso según
// sus preferencias. Los destinatarios se resuelven por rol DENTRO del tenant y
// se comprueba la membresía en `all_user` antes de usar cada token, para que un
// dispositivo con varios tenants nunca reciba un evento ajeno.
// =============================================================================

type PushEventType =
  | "new_order"
  | "order_ready"
  | "paid_order"
  | "low_stock"
  | "out_of_stock"
  | "shift_closed"
  | "call_waiter";

// Todos los perfiles reciben todos los avisos; cada dispositivo decide qué
// muestra según sus preferencias. El cierre de caja es exclusivo de administración.
const PUSH_ROLES: Record<PushEventType, string[]> = {
  new_order: ["admin", "cashier", "waiter", "cook"],
  order_ready: ["admin", "cashier", "waiter", "cook"],
  paid_order: ["admin", "cashier", "waiter", "cook"],
  low_stock: ["admin", "cashier", "waiter", "cook"],
  out_of_stock: ["admin", "cashier", "waiter", "cook"],
  shift_closed: ["admin"],
  call_waiter: ["admin", "cashier", "waiter", "cook"],
};

interface PushTokenEntry {
  token: string;
  email: string;
  deviceId: string;
}

/** Primer valor de texto no vacío entre los campos indicados. */
function firstText(data: unknown, fields: string[]): string | undefined {
  if (!data || typeof data !== "object") return undefined;
  const source = data as Record<string, unknown>;
  for (const field of fields) {
    const value = source[field];
    if (typeof value === "string" && value.trim().length > 0) {
      return value.trim();
    }
  }
  return undefined;
}

async function pushTokensForEvent(
  tenantId: string,
  type: PushEventType,
  excludeUid?: string,
): Promise<PushTokenEntry[]> {
  const users = await tenantCollection(tenantId, "users")
    .where("role", "in", PUSH_ROLES[type])
    .get();
  const emails = new Set<string>();
  const excludedEmails = new Set<string>();
  const actor = excludeUid?.trim().toLowerCase();
  for (const doc of users.docs) {
    const data = doc.data() ?? {};
    const emailValue = data.email;
    const email =
      typeof emailValue === "string" && emailValue.trim().length > 0
        ? emailValue.trim().toLowerCase()
        : undefined;
    const isActor =
      actor !== undefined &&
      actor.length > 0 &&
      (doc.id.toLowerCase() === actor ||
        (typeof data.uid === "string" && data.uid.trim().toLowerCase() === actor) ||
        email === actor);
    if (isActor && email !== undefined) excludedEmails.add(email);
    if (email !== undefined) emails.add(email);
  }
  // Quien originó el cambio no recibe el aviso en ninguno de sus dispositivos.
  for (const email of excludedEmails) emails.delete(email);
  if (emails.size === 0) return [];

  const snapshots = await Promise.all(
    [...emails].map((email) => db.collection("all_user").doc(email).get()),
  );
  const seen = new Set<string>();
  const entries: PushTokenEntry[] = [];
  for (const snapshot of snapshots) {
    if (!snapshot.exists) continue;
    const data = snapshot.data() ?? {};
    const memberships = Array.isArray(data.memberships) ? data.memberships : [];
    const belongs = memberships.some(
      (membership) =>
        membership &&
        typeof membership === "object" &&
        (membership as Record<string, unknown>).tenantId === tenantId,
    );
    if (!belongs) continue;
    const tokens = data.fcmTokens;
    if (!tokens || typeof tokens !== "object") continue;
    for (const [deviceId, token] of Object.entries(
      tokens as Record<string, unknown>,
    )) {
      if (typeof token !== "string" || token.trim().length === 0) continue;
      if (seen.has(token)) continue;
      seen.add(token);
      entries.push({ token, email: snapshot.id, deviceId });
    }
  }
  return entries;
}

/** Marca el evento como procesado una sola vez (idempotencia ante reentregas). */
async function claimPushEvent(
  tenantId: string,
  eventId: string,
): Promise<boolean> {
  try {
    await tenantDoc(tenantId, "_notificationEvents", eventId).create({
      tenantId,
      eventId,
      createdAt: FieldValue.serverTimestamp(),
    });
    return true;
  } catch (error) {
    // ALREADY_EXISTS: el trigger se reejecutó para el mismo evento.
    if ((error as { code?: number }).code === 6) return false;
    throw error;
  }
}

async function dropInvalidTokens(entries: PushTokenEntry[]): Promise<void> {
  if (entries.length === 0) return;
  const byEmail = new Map<string, string[]>();
  for (const entry of entries) {
    const ids = byEmail.get(entry.email) ?? [];
    ids.push(entry.deviceId);
    byEmail.set(entry.email, ids);
  }
  await Promise.all(
    [...byEmail].map(async ([email, deviceIds]) => {
      const ref = db.collection("all_user").doc(email);
      await db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(ref);
        if (!snapshot.exists) return;
        const current = snapshot.data()?.fcmTokens;
        const tokens: Record<string, unknown> =
          current && typeof current === "object"
            ? { ...(current as Record<string, unknown>) }
            : {};
        for (const deviceId of deviceIds) delete tokens[deviceId];
        transaction.update(ref, {
          fcmTokens: tokens,
          updatedAt: FieldValue.serverTimestamp(),
        });
      });
    }),
  );
}

async function notifyTenant(input: {
  tenantId: string;
  type: PushEventType;
  eventId: string;
  title: string;
  body: string;
  orderId?: string;
  excludeUid?: string;
}): Promise<void> {
  const claimed = await claimPushEvent(input.tenantId, input.eventId);
  if (!claimed) return;

  const recipients = await pushTokensForEvent(
    input.tenantId,
    input.type,
    input.excludeUid,
  );
  if (recipients.length === 0) return;

  const data: Record<string, string> = {
    type: input.type,
    tenantId: input.tenantId,
    eventId: input.eventId,
    title: input.title,
    body: input.body,
  };
  if (input.orderId) data.orderId = input.orderId;

  const result = await getMessaging().sendEach(
    recipients.map((entry) => ({
      token: entry.token,
      data,
      android: { priority: "high" as const },
      apns: { payload: { aps: { contentAvailable: true } } },
    })),
  );
  const invalid: PushTokenEntry[] = [];
  result.responses.forEach((response, index) => {
    const code = (response.error as { code?: string } | undefined)?.code ?? "";
    if (
      code.includes("invalid-registration-token") ||
      code.includes("registration-token-not-registered")
    ) {
      invalid.push(recipients[index]);
    }
  });
  if (invalid.length > 0) await dropInvalidTokens(invalid);

  logger.info("Push enviado", {
    tenantId: input.tenantId,
    type: input.type,
    eventId: input.eventId,
    sent: result.successCount,
    failed: result.failureCount,
  });
}

function numericValue(value: unknown): number {
  return typeof value === "number" && Number.isFinite(value) ? value : 0;
}

/**
 * Identificador estable del cambio lógico. Se prefieren los campos de dominio
 * (`createdAt`, `updatedAt`, `closedAt`) sobre `updateTime`: una reescritura
 * metadata no debe generar un eventId nuevo y enviar el aviso otra vez.
 */
function eventMarker(
  snapshot: unknown,
  data: unknown,
  fields: string[] = ["updatedAt"],
): string {
  if (data && typeof data === "object") {
    const record = data as Record<string, unknown>;
    for (const field of fields) {
      const value = record[field];
      if (value instanceof Timestamp) return String(value.toMillis());
      if (typeof value === "string" && value.trim().length > 0) {
        return value.trim();
      }
      if (typeof value === "number" && Number.isFinite(value)) {
        return String(value);
      }
    }
  }
  const updateTime = (
    snapshot as { updateTime?: { toMillis?: () => number } } | undefined
  )?.updateTime;
  if (updateTime && typeof updateTime.toMillis === "function") {
    return String(updateTime.toMillis());
  }
  return "changed";
}

// =============================================================================
// Tipos de entrada
// =============================================================================

interface PlaceOrderItem {
  menuItemId: string;
  quantity: number;
}

interface PlaceOrderPayload {
  tenantId?: string;
  customerName: string;
  customerPhone: string;
  deliveryAddress?: string;
  type: "pickup" | "delivery" | "table";
  tableNumber?: number | null;
  paymentMethod: "cash" | "card" | "nequi" | "daviplata";
  notes?: string;
  items: PlaceOrderItem[];
}

interface UpdateStatusPayload {
  tenantId?: string;
  orderId: string;
  status: OrderStatus;
}

// =============================================================================
// Health check
// =============================================================================

export const health = onRequest((_request, response) => {
  response.status(200).json({
    status: "ok",
    service: "restaurante-mania-functions",
    timestamp: new Date().toISOString(),
  });
});

// =============================================================================
// placeOrder: crea un pedido validando precios en el servidor.
// Evita que un cliente manipule el total enviado desde el dispositivo.
// =============================================================================

export const placeOrder = onCall(async (request: CallableRequest) => {
  const payload = request.data as Partial<PlaceOrderPayload> | undefined;
  if (!payload || typeof payload !== "object") {
    throw new HttpsError("invalid-argument", "El pedido es inválido.");
  }

  const tenantId = resolveTenantId(
    payload as Record<string, unknown>,
    request,
  );
  await assertTenantBillingOperational(tenantId);
  const errors: string[] = [];

  const isTable = payload.type === "table";
  const isDelivery = payload.type === "delivery";
  const deliveryAddress =
    typeof payload.deliveryAddress === "string" ? payload.deliveryAddress.trim() : "";
  if (isTable) {
    if (
      payload.customerName !== undefined &&
      payload.customerName !== null &&
      payload.customerName !== "" &&
      !isValidCustomerName(payload.customerName)
    ) {
      errors.push("El nombre debe tener entre 2 y 80 caracteres.");
    }
    if (
      payload.customerPhone !== undefined &&
      payload.customerPhone !== null &&
      payload.customerPhone !== "" &&
      !isValidPhone(payload.customerPhone)
    ) {
      errors.push("El teléfono debe tener entre 7 y 15 dígitos.");
    }
  } else {
    if (!isValidCustomerName(payload.customerName)) {
      errors.push("El nombre debe tener entre 2 y 80 caracteres.");
    }
    if (!isValidPhone(payload.customerPhone)) {
      errors.push("El teléfono debe tener entre 7 y 15 dígitos.");
    }
  }
  if (!isValidOrderType(payload.type)) {
    errors.push("El tipo de pedido no es válido.");
  }
  if (!isValidPaymentMethod(payload.paymentMethod)) {
    errors.push("El método de pago no es válido.");
  }
  if (payload.type === "table" && !isValidTableNumber(payload.tableNumber)) {
    errors.push(`El número de mesa debe estar entre 1 y ${MAX_TABLE_NUMBER}.`);
  }
  if (isDelivery) {
    if (deliveryAddress.length < 5 || deliveryAddress.length > 160) {
      errors.push("La dirección de domicilio debe tener entre 5 y 160 caracteres.");
    }
  } else if (deliveryAddress.length > 160) {
    errors.push("La dirección no puede superar 160 caracteres.");
  }
  const notes = typeof payload.notes === "string" ? payload.notes.trim() : "";
  if (notes.length > 300) {
    errors.push("Las notas no pueden superar 300 caracteres.");
  }

  const rawItems = Array.isArray(payload.items) ? payload.items : [];
  if (rawItems.length === 0 || rawItems.length > 50) {
    errors.push("El pedido debe tener entre 1 y 50 productos.");
  }

  const quantities = new Map<string, number>();
  for (const item of rawItems) {
    if (!item || typeof item !== "object") {
      errors.push("Hay un producto con formato inválido.");
      continue;
    }
    const { menuItemId, quantity } = item as PlaceOrderItem;
    if (typeof menuItemId !== "string" || menuItemId.length === 0) {
      errors.push("Hay un producto sin identificador.");
      continue;
    }
    if (!isValidQuantity(quantity)) {
      errors.push("Las cantidades deben ser enteros entre 1 y 20.");
      continue;
    }
    const next = (quantities.get(menuItemId) ?? 0) + quantity;
    if (next > 20) {
      errors.push("La cantidad total por producto no puede superar 20.");
      continue;
    }
    quantities.set(menuItemId, next);
  }

  if (errors.length > 0) {
    throw new HttpsError("invalid-argument", errors.join(" "), { errors });
  }

  // Precios siempre desde Firestore del tenant, nunca desde el cliente.
  const ids = [...quantities.keys()];
  const refs = ids.map((id) => tenantDoc(tenantId, "menuItems", id));
  const snapshots = await db.getAll(...refs);

  const lines: PricedLine[] = [];
  const missing: string[] = [];

  snapshots.forEach((snapshot) => {
    if (!snapshot.exists) {
      missing.push(snapshot.id);
      return;
    }
    const data = snapshot.data() ?? {};
    const quantity = quantities.get(snapshot.id) ?? 0;
    if (data.status === "unavailable") {
      missing.push(String(data.name ?? snapshot.id));
      return;
    }
    const price = typeof data.price === "number" ? data.price : 0;
    if (price <= 0) {
      missing.push(String(data.name ?? snapshot.id));
      return;
    }
    lines.push({
      menuItemId: snapshot.id,
      name: String(data.name ?? "Producto"),
      price,
      quantity,
      emoji: String(data.emoji ?? "🍽️"),
    });

  });

  if (missing.length > 0) {
    throw new HttpsError(
      "failed-precondition",
      `Productos no disponibles: ${missing.join(", ")}`,
      { unavailable: missing },
    );
  }

  // Un ingrediente de la receta sin documento se considera agotado, no ilimitado.
  // Plan Básico: sin inventario operativo (no valida ni bloquea por stock).
  const inventoryEnabled = await tenantHasInventoryFeature(tenantId);
  const menuById = new Map(
    snapshots
      .filter((snapshot) => snapshot.exists)
      .map((snapshot) => [
        snapshot.id,
        (snapshot.data() ?? {}) as Record<string, unknown>,
      ]),
  );
  const consumption = consumptionForLines(lines, menuById);
  if (inventoryEnabled && consumption.size > 0) {
    const ingredientSnapshots = await db.getAll(
      ...[...consumption.keys()].map((id) =>
        tenantDoc(tenantId, "ingredients", id),
      ),
    );
    const insufficient: string[] = [];
    for (const snapshot of ingredientSnapshots) {
      const data = snapshot.exists ? snapshot.data() ?? {} : {};
      const stock =
        typeof data.stock === "number" && Number.isFinite(data.stock)
          ? data.stock
          : 0;
      const required = consumption.get(snapshot.id) ?? 0;
      if (required > stock + 0.0001) {
        const name =
          typeof data.name === "string" && data.name.length > 0
            ? data.name
            : snapshot.id;
        insufficient.push(`${name}: se requieren ${required}, hay ${stock}`);
      }
    }
    if (insufficient.length > 0) {
      throw new HttpsError(
        "failed-precondition",
        `Ingredientes insuficientes. ${insufficient.join(". ")}.`,
        { insufficientItems: insufficient },
      );
    }
  }

  const totals = computeTotals(lines);
  const now = Timestamp.now();
  const code = buildOrderCode(
    now.toDate(),
    Math.random().toString(36).slice(2, 6).toUpperCase(),
  );

  const resolvedCustomerName =
    isTable && (typeof payload.customerName !== "string" || !payload.customerName.trim())
      ? `Mesa ${payload.tableNumber}`
      : String(payload.customerName).trim();
  const resolvedCustomerPhone =
    isTable && (typeof payload.customerPhone !== "string" || !payload.customerPhone.trim())
      ? ""
      : String(payload.customerPhone).trim();

  const orderRef = tenantCollection(tenantId, "orders").doc();
  await db.runTransaction(async (transaction) => {
    // Pendiente no consume ingredientes; el descuento ocurre en updateOrderStatus.
    transaction.set(orderRef, {
      tenantId,
      code,
      customerName: resolvedCustomerName,
      customerPhone: resolvedCustomerPhone,
      deliveryAddress: isDelivery ? deliveryAddress : "",
      type: payload.type,
      tableNumber: payload.type === "table" ? payload.tableNumber ?? null : null,
      items: lines,
      subtotal: totals.subtotal,
      tax: totals.tax,
      total: totals.total,
      status: "pending",
      paymentStatus: "pending",
      inventoryDeducted: false,
      paymentMethod: payload.paymentMethod,
      notes,
      source: request.auth ? "app" : "web",
      createdBy: request.auth?.uid ?? null,
      createdAt: now,
      updatedAt: now,
    });
  });

  if (isTable && isValidTableNumber(payload.tableNumber)) {
    const tableQuery = await tenantCollection(tenantId, "tables")
      .where("number", "==", payload.tableNumber)
      .limit(1)
      .get();
    const tableDoc = tableQuery.docs[0];
    if (tableDoc) {
      await tableDoc.ref.update({
        status: "ocupada",
        currentOrderId: orderRef.id,
        updatedAt: now,
      });
    }
  }

  logger.info("Pedido creado", {
    tenantId,
    orderId: orderRef.id,
    code,
    total: totals.total,
  });

  return {
    tenantId,
    id: orderRef.id,
    code,
    subtotal: totals.subtotal,
    tax: totals.tax,
    total: totals.total,
    itemCount: totals.count,
  };
});

// =============================================================================
// syncMenuStatusOnIngredientChange: persistir la disponibilidad derivada del
// stock. La web y la app siguen calculando `maxServings` al leer, pero el
// estado escrito en Firestore debe quedar sincronizado para el catálogo, los
// pedidos y cualquier consumer externo.
// =============================================================================

export const syncMenuStatusOnIngredientChange = onDocumentWritten(
  "tenants/{tenantId}/ingredients/{ingredientId}",
  async (event) => {
    const tenantId = event.params.tenantId;
    const changedId = event.params.ingredientId;
    const inventoryEnabled = await tenantHasInventoryFeature(tenantId);
    if (!inventoryEnabled) {
      logger.info("Inventario deshabilitado por plan; se omite sync de menú por stock", { tenantId, ingredientId: changedId });
      return;
    }
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    const menuSnapshot = await tenantCollection(tenantId, "menuItems").get();
    const affected = menuSnapshot.docs.filter((doc) =>
      readRecipe(doc.data()?.recipe).some(
        (line) => line.ingredientId === changedId,
      ),
    );
    if (affected.length === 0) return;

    const ingredientIds = [
      ...new Set(
        affected.flatMap((doc) =>
          readRecipe(doc.data()?.recipe).map((line) => line.ingredientId),
        ),
      ),
    ];
    const stockSnapshots = await Promise.all(
      ingredientIds.map((id) =>
        tenantDoc(tenantId, "ingredients", id).get(),
      ),
    );
    const stocks = new Map<string, number>();
    for (const snapshot of stockSnapshots) {
      const stock = snapshot.exists ? snapshot.data()?.stock : 0;
      // Ingrediente sin documento = agotado; nunca se trata como ilimitado.
      stocks.set(
        snapshot.id,
        typeof stock === "number" && Number.isFinite(stock) ? stock : 0,
      );
    }

    const updates: string[] = [];
    await Promise.all(
      affected.map(async (doc) => {
        const data = doc.data() ?? {};
        const next = deriveMenuItemStatus(
          readRecipe(data.recipe),
          stocks,
          data.manualStatus,
        );
        if (data.status === next.status) return;
        await doc.ref.update({
          status: next.status,
          statusReason: "ingredients",
          statusUpdatedAt: FieldValue.serverTimestamp(),
        });
        updates.push(`${doc.id}→${next.status}`);
      }),
    );

    logger.info("Estado de menú recalculado por stock", {
      tenantId,
      ingredientId: changedId,
      updates,
    });

    // Aviso solo al cruzar un umbral, no en cada escritura posterior. El
    // agotamiento manda y sustituye al aviso de stock bajo del mismo cambio.
    const beforeStock = numericValue(before?.stock);
    const beforeMin = numericValue(before?.minStock);
    const afterStock = numericValue(after?.stock);
    const afterMin = numericValue(after?.minStock);
    const wasLow =
      before !== undefined && beforeMin > 0 && beforeStock <= beforeMin;
    const isLow = after !== undefined && afterMin > 0 && afterStock <= afterMin;
    const wasOut = before !== undefined && beforeStock <= 0;
    const isOut = after !== undefined && afterStock <= 0;
    const name =
      typeof after?.name === "string" && after.name.length > 0
        ? after.name
        : changedId;
    const unit = typeof after?.unit === "string" ? after.unit : "";
    const actorUid = firstText(after, ["updatedBy", "lastChangedBy"]);
    const marker = eventMarker(event.data?.after, after, ["updatedAt"]);

    if (!wasOut && isOut) {
      await notifyTenant({
        tenantId,
        type: "out_of_stock",
        eventId: `out_of_stock:${tenantId}:${changedId}:${marker}`,
        title: `Sin stock: ${name}`,
        body: `Agotado · mínimo ${afterMin} ${unit}`.trim(),
        orderId: changedId,
        excludeUid: actorUid,
      });
    } else if (!wasLow && isLow) {
      await notifyTenant({
        tenantId,
        type: "low_stock",
        eventId: `low_stock:${tenantId}:${changedId}:${marker}`,
        title: `Stock bajo: ${name}`,
        body: `Quedan ${afterStock} ${unit} · mínimo ${afterMin} ${unit}`.trim(),
        orderId: changedId,
        excludeUid: actorUid,
      });
    }
  },
);

// =============================================================================
// updateOrderStatus: cambios de estado con control de rol y transiciones.
// =============================================================================

export const updateOrderStatus = onCall(async (request: CallableRequest) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Debes iniciar sesión.");
  }

  const payload = request.data as Partial<UpdateStatusPayload> | undefined;
  const tenantId = resolveTenantId(
    (payload ?? {}) as Record<string, unknown>,
    request,
  );
  const role = await roleInTenant(tenantId, request);
  if (!role) {
    throw new HttpsError("permission-denied", "Tu cuenta no tiene un rol asignado.");
  }
  await assertTenantBillingOperational(tenantId);
  const inventoryEnabled = await tenantHasInventoryFeature(tenantId);

  const orderId = payload?.orderId;
  const target = payload?.status;

  if (typeof orderId !== "string" || orderId.length === 0) {
    throw new HttpsError("invalid-argument", "Falta el identificador del pedido.");
  }
  if (typeof target !== "string" || !ORDER_STATUSES.includes(target as OrderStatus)) {
    throw new HttpsError("invalid-argument", "Falta el nuevo estado.");
  }

  const orderRef = tenantDoc(tenantId, "orders", orderId);

  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(orderRef);
    if (!snapshot.exists) {
      throw new HttpsError("not-found", "El pedido no existe.");
    }

    const data = snapshot.data() ?? {};
    const current = data.status as OrderStatus;
    const orderType = data.type as "pickup" | "delivery" | "table" | undefined;
    const items = Array.isArray(data.items) ? data.items : [];

    if (!canTransition(role, current, target as OrderStatus, orderType)) {
      throw new HttpsError(
        "permission-denied",
        `No puedes pasar de "${current}" a "${target}" con el rol ${role}.`,
      );
    }

    const patch: Record<string, unknown> = {
      status: target,
      updatedAt: FieldValue.serverTimestamp(),
      lastChangedBy: request.auth?.uid ?? null,
      updatedBy: request.auth?.uid ?? null,
    };

    if (target === "delivered" || target === "sent") {
      patch.paymentStatus = "paid";
    }
    if (target === "cancelled") {
      patch.paymentStatus = "refunded";
    }

    // Inventario: `pending` no descuenta. Al avanzar a cualquier estado superior
    // se descuenta una sola vez; al cancelar se repone. Todo dentro del tenant.
    // Plan Básico: sin inventario operativo.
    const deducted = data.inventoryDeducted === true;
    const shouldDeduct =
      inventoryEnabled &&
      !deducted &&
      (target === "confirmed" ||
        target === "preparing" ||
        target === "ready" ||
        target === "sent" ||
        target === "delivered");
    if (inventoryEnabled && (shouldDeduct || (target === "cancelled" && deducted))) {
      const menuIds = [
        ...new Set(
          items
            .map((line: { menuItemId?: string }) => line.menuItemId)
            .filter((id): id is string => typeof id === "string"),
        ),
      ];
      const menuById = await loadMenuByIdForTransaction(
        transaction,
        tenantId,
        menuIds,
      );
      const consumption = consumptionForLines(
        items as Array<{ menuItemId?: string; quantity?: number }>,
        menuById,
      );
      const ingSnaps = await Promise.all(
        [...consumption.keys()].map((id) =>
          transaction.get(tenantDoc(tenantId, "ingredients", id)),
        ),
      );
      for (const snap of ingSnaps) {
        if (!snap.exists) continue;
        const ingredientData = snap.data() ?? {};
        const stock =
          typeof ingredientData.stock === "number" &&
          Number.isFinite(ingredientData.stock)
            ? ingredientData.stock
            : 0;
        const qty = consumption.get(snap.id) ?? 0;
        const next = shouldDeduct ? stock - qty : stock + qty;
        transaction.update(snap.ref, {
          stock: next < 0 ? 0 : next,
          updatedAt: FieldValue.serverTimestamp(),
          updatedBy: request.auth?.uid ?? null,
        });
      }
      patch.inventoryDeducted = shouldDeduct;
    }

    transaction.update(orderRef, patch);

    // Liberar la mesa al cerrar el pedido.
    const tableNumber = data.tableNumber;
    if (
      typeof tableNumber === "number" &&
      (target === "delivered" || target === "sent" || target === "cancelled")
    ) {
      const tableQuery = await tenantCollection(tenantId, "tables")
        .where("number", "==", tableNumber)
        .limit(1)
        .get();
      const tableDoc = tableQuery.docs[0];
      if (tableDoc) {
        transaction.update(tableDoc.ref, {
          status: "libre",
          currentOrderId: null,
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    }

    return { tenantId, orderId, status: target };
  });
});

// =============================================================================
// onOrderCreated: métricas diarias idempotentes.
// =============================================================================

export const onOrderCreated = onDocumentCreated(
  "tenants/{tenantId}/orders/{orderId}",
  async (event) => {
    const snapshot = event.data;
    if (!snapshot) return;

    const tenantId = event.params.tenantId;
    const data = snapshot.data();
    const createdAt = data.createdAt;
    const date =
      createdAt instanceof Timestamp ? createdAt.toDate() : new Date();
    const key = dayKey(date);
    const statsRef = tenantDoc(tenantId, "stats", `daily-${key}`);
    const markerRef = tenantDoc(tenantId, "_processedEvents", event.id);

    const total = typeof data.total === "number" ? data.total : 0;
    const items = Array.isArray(data.items) ? data.items : [];
    const itemCount = items.reduce(
      (sum: number, item: { quantity?: number }) =>
        sum + (typeof item.quantity === "number" ? item.quantity : 0),
      0,
    );
    const type = typeof data.type === "string" ? data.type : "pickup";
    const paymentMethod =
      typeof data.paymentMethod === "string" ? data.paymentMethod : "cash";

    await db.runTransaction(async (transaction) => {
      const marker = await transaction.get(markerRef);
      if (marker.exists) return;

      const stats = await transaction.get(statsRef);
      const current = stats.data() ?? {};

      transaction.set(
        statsRef,
        {
          day: key,
          orders: Number(current.orders ?? 0) + 1,
          items: Number(current.items ?? 0) + itemCount,
          grossSales: Number(current.grossSales ?? 0) + total,
          byType: {
            ...(current.byType ?? {}),
            [type]: Number(current.byType?.[type] ?? 0) + 1,
          },
          byPaymentMethod: {
            ...(current.byPaymentMethod ?? {}),
            [paymentMethod]:
              Number(current.byPaymentMethod?.[paymentMethod] ?? 0) + total,
          },
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );

      transaction.set(markerRef, {
        tenantId,
        collection: "orders",
        documentId: event.params.orderId,
        processedAt: FieldValue.serverTimestamp(),
      });
    });

    logger.info("Métricas diarias actualizadas", {
      tenantId,
      day: key,
      orderId: event.params.orderId,
    });

    await notifyTenant({
      tenantId,
      type: "new_order",
      eventId: `new_order:${tenantId}:${event.params.orderId}:${eventMarker(event.data, data, ["createdAt"])}`,
      title: `Pedido nuevo ${typeof data.code === "string" ? data.code : event.params.orderId}`,
      body: `${typeof data.customerName === "string" ? data.customerName : "Cliente"} · $${total.toFixed(0)}`,
      orderId: event.params.orderId,
      excludeUid: firstText(data, ["createdBy"]),
    });
  },
);

// =============================================================================
// notifyOrderReady: aviso cuando un pedido pasa a "listo".
// =============================================================================

export const notifyOrderReady = onDocumentUpdated(
  "tenants/{tenantId}/orders/{orderId}",
  async (event) => {
    if (!event.data) return;
    const before = event.data.before.data();
    const after = event.data.after.data();
    if (before?.status === "ready" || after?.status !== "ready") return;

    const tenantId = event.params.tenantId;
    const orderId = event.params.orderId;
    const code = typeof after.code === "string" ? after.code : orderId;
    const customerName =
      typeof after.customerName === "string" ? after.customerName : "Cliente";
    const orderType =
      typeof after.type === "string" ? after.type : "pickup";

    await notifyTenant({
      tenantId,
      type: "order_ready",
      eventId: `order_ready:${tenantId}:${orderId}:${eventMarker(event.data.after, after, ["updatedAt"])}`,
      title: `Pedido listo ${code}`,
      body: `${customerName} · ${orderType}`,
      orderId,
      excludeUid: firstText(after, ["lastChangedBy", "updatedBy"]),
    });
  },
);

// =============================================================================
// notifyOrderPaid: aviso cuando se registra el cobro de un pedido.
// =============================================================================

export const notifyOrderPaid = onDocumentUpdated(
  "tenants/{tenantId}/orders/{orderId}",
  async (event) => {
    if (!event.data) return;
    const before = event.data.before.data();
    const after = event.data.after.data();
    if (before?.paymentStatus === "paid" || after?.paymentStatus !== "paid") {
      return;
    }

    const tenantId = event.params.tenantId;
    const orderId = event.params.orderId;
    const code = typeof after.code === "string" ? after.code : orderId;
    const customerName =
      typeof after.customerName === "string" ? after.customerName : "Cliente";
    const total = numericValue(after.total);

    await notifyTenant({
      tenantId,
      type: "paid_order",
      eventId: `paid_order:${tenantId}:${orderId}:${eventMarker(event.data.after, after, ["paidAt", "updatedAt"])}`,
      title: `Pedido cobrado ${code}`,
      body: `${customerName} · $${total.toFixed(0)}`,
      orderId,
      excludeUid: firstText(after, [
        "paidBy",
        "lastChangedBy",
        "updatedBy",
      ]),
    });
  },
);

// =============================================================================
// notifyShiftClosed: aviso al cerrar un turno de caja.
// =============================================================================

export const notifyShiftClosed = onDocumentWritten(
  "tenants/{tenantId}/cashShifts/{shiftId}",
  async (event) => {
    if (!event.data) return;
    const before = event.data.before.data();
    const after = event.data.after.data();
    if (!after || before?.status === "closed" || after.status !== "closed") {
      return;
    }

    const tenantId = event.params.tenantId;
    const shiftId = event.params.shiftId;
    await notifyTenant({
      tenantId,
      type: "shift_closed",
      eventId: `shift_closed:${tenantId}:${shiftId}:${eventMarker(event.data.after, after, ["updatedAt", "closedAt"])}`,
      title: "Turno cerrado",
      body: `Cierre $${numericValue(after.total).toFixed(0)} · ${numericValue(after.orderCount)} pedido(s)`,
      orderId: shiftId,
      excludeUid: firstText(after, ["closedBy", "lastChangedBy"]),
    });
  },
);

// =============================================================================
// notifyCallWaiter: un cliente en mesa solicita atención desde la web pública.
// =============================================================================

export const onTableCallCreated = onDocumentCreated(
  "tenants/{tenantId}/tableCalls/{callId}",
  async (event) => {
    if (!event.data) return;
    const data = event.data.data() ?? {};
    const tenantId = event.params.tenantId;
    const callId = event.params.callId;
    const tableNumber = numericValue(data.tableNumber);
    if (!Number.isInteger(tableNumber) || tableNumber < 1) return;

    await notifyTenant({
      tenantId,
      type: "call_waiter",
      eventId: `call_waiter:${tenantId}:${callId}`,
      title: `Mesa ${tableNumber} necesita atención`,
      body: `Un cliente llamó al mesero desde la mesa ${tableNumber}.`,
    });
  },
);

// =============================================================================
// syncAllUserOnUserWrite:Memberships globales al crear/editar/borrar cuentas.
// La APK y la web solo escriben `tenants/{tenant}/users`; este trigger es la
// única fuente de verdad de `all_user/{email}` (tokens push incluidos).
// =============================================================================

export const syncAllUserOnUserWrite = onDocumentWritten(
  "tenants/{tenantId}/users/{userId}",
  async (event) => {
    if (!event.data) return;
    const tenantId = event.params.tenantId;
    const userId = event.params.userId;
    const before = event.data.before.data();
    const after = event.data.after.data();
    const oldEmail = normalizeAllUserEmail(before?.email);
    const newEmail = normalizeAllUserEmail(after?.email);

    // Cambio de correo: sacar la membresía del documento anterior.
    if (oldEmail && oldEmail !== newEmail) {
      await mutateAllUser(oldEmail, (memberships) =>
        memberships.filter((membership) => membership.tenantId !== tenantId),
      );
    }

    // Baja: solo se quita la membresía si no queda otro perfil del mismo
    // correo en el tenant. Los eventos de Eventarc no garantizan orden: en una
    // migración u-… → UID real el borrado puede llegar DESPUÉS del alta y no
    // debe deshacer la membresía recién reconstruida.
    if (!after) {
      if (!oldEmail) return;
      const remaining = await tenantCollection(tenantId, "users")
        .where("email", "==", oldEmail)
        .limit(1)
        .get();
      if (!remaining.empty) {
        const survivor = remaining.docs[0];
        const survivorData = survivor.data() ?? {};
        const survivorRole = firstText(survivorData, ["role"]) ?? "";
        if (!USER_ROLES.has(survivorRole)) {
          await mutateAllUser(oldEmail, (memberships) =>
            memberships.filter((membership) => membership.tenantId !== tenantId),
          );
          return;
        }
        const survivorUid =
          firstText(survivorData, ["uid"]) ?? survivor.id;
        await mutateAllUser(
          oldEmail,
          (memberships) => [
            ...memberships.filter(
              (membership) => membership.tenantId !== tenantId,
            ),
            {
              tenantId,
              role: survivorRole,
              uid: survivorUid,
              name: firstText(survivorData, ["name"]) ?? oldEmail,
              email: oldEmail,
            },
          ],
          firstText(survivorData, ["name"]) ?? oldEmail,
        );
      }
      return;
    }
    if (!newEmail) return;
    const role = firstText(after, ["role"]) ?? "";
    if (!USER_ROLES.has(role)) {
      // Un rol inválido no debe dejar una membresía huérfana en el índice.
      await mutateAllUser(newEmail, (memberships) =>
        memberships.filter((membership) => membership.tenantId !== tenantId),
      );
      return;
    }
    const uid = firstText(after, ["uid"]) ?? userId;
    const name = firstText(after, ["name"]) ?? newEmail;

    // Alta o edición: reemplazar solo la membresía de este tenant para que el
    // trigger sea idempotente y no duplique entradas en reentregas.
    await mutateAllUser(
      newEmail,
      (memberships) => [
        ...memberships.filter((membership) => membership.tenantId !== tenantId),
        { tenantId, role, uid, name, email: newEmail },
      ],
      name,
    );
  },
);

// =============================================================================
// Cuentas del POS: alta con UID real de Firebase y resolución del perfil del
// usuario autenticado. Ambas operaciones usan Admin SDK, así que funcionan para
// cualquier tenant (incluidos los creados desde la APK) sin relajar reglas.
// =============================================================================

/** Correo verificado del token; las cuentas del POS siempre son email/password. */
function callableEmail(request: CallableRequest): string | null {
  return normalizeAllUserEmail(request.auth?.token.email);
}

/**
 * Alta/edición de un usuario del tenant con su UID real de Firebase.
 *
 * Si el correo ya tiene cuenta se reutiliza su UID (nunca se crea otra). Si no
 * existe se crea con una contraseña aleatoria que nadie conoce: el usuario
 * establece la suya con «Recuperar contraseña» desde la APK.
 */
export const createTenantUser = onCall(async (request: CallableRequest) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Debes iniciar sesión.");
  }
  const payload = (request.data ?? {}) as Record<string, unknown>;
  const tenantId =
    normalizeTenantId(payload.tenantId) ??
    normalizeTenantId(request.auth.token.tenantId) ??
    DEFAULT_TENANT_ID;
  const callerRole = await roleInTenant(tenantId, request);
  if (callerRole !== "admin") {
    throw new HttpsError(
      "permission-denied",
      "Solo un administrador puede gestionar usuarios.",
    );
  }
  await assertTenantBillingOperational(tenantId);

  const name = firstText(payload, ["name"]) ?? "";
  const email = normalizeAllUserEmail(payload.email);
  const role = firstText(payload, ["role"]) ?? "";
  if (name.length < 2 || name.length > 120) {
    throw new HttpsError("invalid-argument", "El nombre debe tener entre 2 y 120 caracteres.");
  }
  if (!email) {
    throw new HttpsError("invalid-argument", "Correo inválido.");
  }
  if (!USER_ROLES.has(role)) {
    throw new HttpsError(
      "invalid-argument",
      "Rol inválido. Usa admin, cashier, waiter o cook.",
    );
  }

  const auth = getAuth();
  let uid: string;
  try {
    uid = (await auth.getUserByEmail(email)).uid;
  } catch (error) {
    const code = (error as { code?: string }).code;
    if (code !== "auth/user-not-found") throw error;
    uid = (
      await auth.createUser({
        email,
        displayName: name,
        // Contraseña de invitación: se descarta; el usuario la cambia por
        // «Recuperar contraseña». Así el provider email/password existe.
        password: randomBytes(32).toString("base64url"),
      })
    ).uid;
  }

  const ref = tenantDoc(tenantId, "users", uid);
  const existing = (await ref.get()).data() ?? {};
  const createdAt = firstText(existing, ["createdAt"]) ?? new Date().toISOString();
  const now = new Date().toISOString();
  // `uid` siempre presente: el trigger syncAllUserOnUserWrite lo usa para la
  // memberships global y el login lo consulta por el UID del token.
  await ref.set({
    uid,
    name,
    email,
    role,
    status: "active",
    createdAt,
    updatedAt: now,
  });

  return { id: uid, uid, name, email, role, status: "active", createdAt };
});

/**
 * Perfil del usuario autenticado en un tenant. La fuente de verdad es su propia
 * entrada en `all_user`: si tiene membership en el tenant, se devuelve el
 * perfil aunque el documento se creara con un ID local (datos históricos).
 */
export const getMyTenantProfile = onCall(async (request: CallableRequest) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Debes iniciar sesión.");
  }
  const payload = (request.data ?? {}) as Record<string, unknown>;
  const tenantId =
    normalizeTenantId(payload.tenantId) ??
    normalizeTenantId(request.auth.token.tenantId) ??
    DEFAULT_TENANT_ID;
  const email = callableEmail(request);
  if (!email) {
    throw new HttpsError(
      "failed-precondition",
      "La cuenta no tiene un correo asociado.",
    );
  }

  const allUser = await db.collection("all_user").doc(email).get();
  const membership = readAllUserMemberships(
    allUser.data()?.memberships,
  ).find((entry) => entry.tenantId === tenantId);
  if (!membership || !USER_ROLES.has(membership.role)) {
    throw new HttpsError(
      "permission-denied",
      "Tu cuenta no tiene un rol asignado en este restaurante.",
    );
  }

  let uid = membership.uid;
  let profile = uid ? await tenantDoc(tenantId, "users", uid).get() : null;
  if (!profile?.exists) {
    // Memberships antiguas con UID local: si el perfil correcto ya existe con
    // el UID real del token, lo usamos sin depender de reescribir el índice.
    const owned = await tenantCollection(tenantId, "users")
      .where("uid", "==", request.auth.uid)
      .limit(1)
      .get();
    if (!owned.empty) {
      profile = owned.docs[0];
      uid = owned.docs[0].id;
    }
  }
  if (!profile?.exists) {
    throw new HttpsError("not-found", "No se encontró el perfil del usuario.");
  }

  const data = profile.data() ?? {};
  return {
    id: uid,
    uid,
    name: firstText(data, ["name"]) ?? firstText(data, ["email"]) ?? email,
    email,
    role: membership.role,
    status: firstText(data, ["status"]) ?? "active",
  };
});

// =============================================================================
// dailySalesReport: consolidado del día anterior en reports/{day}.
// =============================================================================

export const dailySalesReport = onSchedule(
  { schedule: "every day 03:00", timeZone: "America/Bogota" },
  async () => {
    const end = new Date();
    end.setUTCHours(0, 0, 0, 0);
    const start = new Date(end);
    start.setUTCDate(start.getUTCDate() - 1);
    const key = dayKey(start);

    const tenants = await db.collection("tenants").get();
    for (const tenant of tenants.docs) {
      const tenantId = tenant.id;
      const snapshot = await tenantCollection(tenantId, "orders")
        .where("paymentStatus", "==", "paid")
        .where("createdAt", ">=", Timestamp.fromDate(start))
        .where("createdAt", "<", Timestamp.fromDate(end))
        .get();

      let total = 0;
      let itemCount = 0;
      const byPaymentMethod: Record<string, number> = {};
      const byProduct: Record<string, { quantity: number; total: number }> = {};

      snapshot.forEach((doc) => {
        const data = doc.data();
        const orderTotal = typeof data.total === "number" ? data.total : 0;
        total += orderTotal;

        const method =
          typeof data.paymentMethod === "string" ? data.paymentMethod : "cash";
        byPaymentMethod[method] = (byPaymentMethod[method] ?? 0) + orderTotal;

        const items = Array.isArray(data.items) ? data.items : [];
        for (const item of items as Array<{
          name?: string;
          price?: number;
          quantity?: number;
        }>) {
          const quantity =
            typeof item.quantity === "number" ? item.quantity : 0;
          const price = typeof item.price === "number" ? item.price : 0;
          const name = String(item.name ?? "Producto");
          itemCount += quantity;
          const entry = byProduct[name] ?? { quantity: 0, total: 0 };
          byProduct[name] = {
            quantity: entry.quantity + quantity,
            total: entry.total + price * quantity,
          };
        }
      });

      const topProducts = Object.entries(byProduct)
        .sort((a, b) => b[1].quantity - a[1].quantity)
        .slice(0, 10)
        .map(([name, value]) => ({ name, ...value }));

      await tenantDoc(tenantId, "reports", `daily-${key}`).set(
        {
          tenantId,
          day: key,
          orders: snapshot.size,
          items: itemCount,
          total,
          averageTicket: snapshot.size === 0 ? 0 : total / snapshot.size,
          byPaymentMethod,
          topProducts,
          generatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );

      logger.info("Reporte diario generado", {
        tenantId,
        day: key,
        total,
      });
    }
  },
);
