import { NextResponse } from "next/server";
import { syncMenuStatusesFromStock } from "@/lib/menu";
import { getOrderById, OrderValidationError, updateOrder } from "@/lib/orders";
import { ORDER_READ_ROLES, ORDER_WRITE_ROLES, requireApiRole } from "@/lib/api-auth";
import { resolveTenantFromRequest } from "@/lib/tenants";
import type { OrderStatus, PaymentStatus } from "@/lib/types";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const NO_STORE = { "Cache-Control": "no-store" } as const;

function publicOrderView(order: Record<string, unknown>) {
  const items = Array.isArray(order.items)
    ? order.items.map((item) => {
        if (!item || typeof item !== "object") return null;
        const row = item as Record<string, unknown>;
        return {
          menuItemId: row.menuItemId ?? row.id,
          name: row.name,
          quantity: row.quantity,
          price: row.price,
          emoji: row.emoji ?? "🍽️",
          imageUrl: row.imageUrl ?? row.image ?? "",
        };
      }).filter(Boolean)
    : [];
  return {
    id: order.id,
    code: order.code,
    status: order.status,
    type: order.type,
    createdAt: order.createdAt,
    items,
    subtotal: order.subtotal,
    tax: order.tax,
    total: order.total,
    paymentMethod: order.paymentMethod,
    paymentStatus: order.paymentStatus,
    tableNumber: order.tableNumber ?? null,
  };
}

export async function GET(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const tenantId = resolveTenantFromRequest(request);
  const { id } = await params;
  const order = await getOrderById(id, tenantId);
  if (!order) {
    return NextResponse.json(
      { error: "Pedido no encontrado o no accesible." },
      { status: 404, headers: NO_STORE },
    );
  }

  const auth = await requireApiRole(request, tenantId, ORDER_READ_ROLES);
  if (auth.error) {
    return NextResponse.json(
      { order: publicOrderView(order as unknown as Record<string, unknown>) },
      { headers: NO_STORE },
    );
  }
  return NextResponse.json({ order }, { headers: NO_STORE });
}

export async function PATCH(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const tenantId = resolveTenantFromRequest(request);
  const auth = await requireApiRole(request, tenantId, ORDER_WRITE_ROLES);
  if (auth.error) return auth.error;
  const { id } = await params;
  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json({ error: "JSON inválido." }, { status: 400 });
  }
  if (!body || typeof body !== "object") {
    return NextResponse.json({ error: "Cuerpo inválido." }, { status: 400 });
  }
  const raw = body as Record<string, unknown>;
  const patch: {
    status?: OrderStatus;
    paymentStatus?: PaymentStatus;
    inventoryDeducted?: boolean;
    createdAt?: string;
    paidAt?: string;
    paidBy?: string;
    paidByName?: string;
    lastChangedBy?: string;
    updatedBy?: string;
    updatedByName?: string;
  } = {};
  if (typeof raw.status === "string") patch.status = raw.status as OrderStatus;
  if (typeof raw.paymentStatus === "string") {
    patch.paymentStatus = raw.paymentStatus as PaymentStatus;
  }
  if (typeof raw.inventoryDeducted === "boolean") {
    patch.inventoryDeducted = raw.inventoryDeducted;
  }
  if (typeof raw.createdAt === "string") patch.createdAt = raw.createdAt;
  if (typeof raw.paidAt === "string") patch.paidAt = raw.paidAt;
  if (typeof raw.paidBy === "string") patch.paidBy = raw.paidBy;
  if (typeof raw.paidByName === "string") patch.paidByName = raw.paidByName;
  if (typeof raw.lastChangedBy === "string") {
    patch.lastChangedBy = raw.lastChangedBy;
  }
  if (typeof raw.updatedBy === "string") patch.updatedBy = raw.updatedBy;
  if (typeof raw.updatedByName === "string") {
    patch.updatedByName = raw.updatedByName;
  }
  if (
    !patch.status &&
    !patch.paymentStatus &&
    patch.inventoryDeducted === undefined &&
    !patch.createdAt &&
    !patch.paidAt &&
    !patch.paidBy &&
    !patch.paidByName &&
    !patch.lastChangedBy &&
    !patch.updatedBy &&
    !patch.updatedByName
  ) {
    return NextResponse.json(
      { error: "No hay cambios para aplicar." },
      { status: 400 },
    );
  }

  try {
    const order = await updateOrder(id, patch, tenantId);
    if (!order) {
      return NextResponse.json(
        { error: "Pedido no encontrado." },
        { status: 404 },
      );
    }
    let updatedMenuItems: string[] = [];
    // Solo reconciliar menú cuando cambia estado (ahí ocurre descuento/reposición de inventario).
    // Evita lecturas completas de ingredients+menuItems en PATCH de pago/metadata.
    if (patch.status) {
      try {
        updatedMenuItems = await syncMenuStatusesFromStock(tenantId);
      } catch (error) {
        console.error("[api/orders] No se pudo reconciliar el menǧ:", error);
      }
    }
    return NextResponse.json(
      { order, updatedMenuItems },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (error) {
    if (error instanceof OrderValidationError) {
      return NextResponse.json({ errors: error.errors }, { status: 400 });
    }
    return NextResponse.json(
      { error: "No se pudo actualizar el pedido." },
      { status: 500 },
    );
  }
}
