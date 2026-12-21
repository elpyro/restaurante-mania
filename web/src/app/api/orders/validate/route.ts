import { NextResponse } from "next/server";
import { getMenu } from "@/lib/menu";
import { getRestaurantConfig } from "@/lib/restaurant-config";
import {
  getInsufficientItems,
  resolveOrderItemOptions,
  restaurantOrderPolicy,
  validateOrderInput,
  validateOrderItems,
  type OrderInputItem,
} from "@/lib/orders";
import { checkRateLimit, rateLimitKey, rateLimitResponse } from "@/lib/rate-limit";
import { resolveTenantFromRequest } from "@/lib/tenants";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const NO_STORE = { "Cache-Control": "no-store" } as const;
const VALIDATE_LIMIT = { limit: 30, windowMs: 5 * 60_000 };

export async function POST(request: Request) {
  const tenantId = resolveTenantFromRequest(request);
  const limit = await checkRateLimit({
    ...VALIDATE_LIMIT,
    key: rateLimitKey("orders-validate", tenantId, request),
  });
  if (!limit.ok) return rateLimitResponse(limit);

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json(
      { ok: false, errors: ["El cuerpo del pedido debe ser JSON válido."] },
      { status: 400, headers: NO_STORE },
    );
  }

  const payload = (body ?? {}) as Record<string, unknown>;
  const stockOnly = payload.stockOnly === true;
  let items: OrderInputItem[];

  if (stockOnly) {
    const validation = validateOrderItems(payload.items);
    if (!validation.ok) {
      return NextResponse.json(
        { ok: false, errors: validation.errors, insufficientItems: [] },
        { status: 400, headers: NO_STORE },
      );
    }
    items = validation.items;
  } else {
    const { config } = await getRestaurantConfig(tenantId);
    const validation = validateOrderInput(body, restaurantOrderPolicy(config));
    if (!validation.ok) {
      return NextResponse.json(
        { ok: false, errors: validation.errors, insufficientItems: [] },
        { status: 400, headers: NO_STORE },
      );
    }
    items = validation.value.items;
  }

  const { items: menuItems } = await getMenu(tenantId);
  const menuById = new Map(menuItems.map((item) => [item.id, item]));
  const unavailable = items
    .map((line) => {
      const item = menuById.get(line.menuItemId);
      if (!item) return `${line.menuItemId} no existe`;
      if (item.status === "unavailable") return `${item.name} no está disponible`;
      return null;
    })
    .filter((v): v is string => Boolean(v));

  if (unavailable.length > 0) {
    return NextResponse.json(
      { ok: false, errors: unavailable, insufficientItems: [] },
      { status: 400, headers: NO_STORE },
    );
  }

  const optionErrors: string[] = [];
  for (const line of items) {
    const item = menuById.get(line.menuItemId);
    if (!item) continue;
    const resolved = resolveOrderItemOptions(item, line.selectedOptions);
    if (!resolved.ok) optionErrors.push(resolved.error);
  }
  if (optionErrors.length > 0) {
    return NextResponse.json(
      { ok: false, errors: optionErrors, insufficientItems: [] },
      { status: 400, headers: NO_STORE },
    );
  }

  try {
    const insufficientItems = await getInsufficientItems(items, menuById, tenantId);
    if (insufficientItems.length > 0) {
      return NextResponse.json(
        {
          ok: false,
          errors: ["Ingredientes insuficientes para algunos platos."],
          insufficientItems,
        },
        { status: 409, headers: NO_STORE },
      );
    }
    return NextResponse.json(
      { ok: true, errors: [], insufficientItems: [] },
      { headers: NO_STORE },
    );
  } catch (error) {
    console.error("[api/orders/validate]", error);
    return NextResponse.json(
      { ok: false, errors: ["No pudimos verificar el stock. Intenta de nuevo."] },
      { status: 500, headers: NO_STORE },
    );
  }
}
