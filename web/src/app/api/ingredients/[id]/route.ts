import { NextResponse } from "next/server";
import {
  deleteDocument,
  getDocument,
  isFirestoreConfigured,
  setDocument,
  tenantPath,
} from "@/lib/firebase/rest";
import { INVENTORY_ROLES, requireApiRole } from "@/lib/api-auth";
import { syncMenuStatusesFromStock } from "@/lib/menu";
import { resolveTenantFromRequest } from "@/lib/tenants";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const NO_STORE = { "Cache-Control": "no-store" } as const;

function numberField(value: unknown): number | null {
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0) {
    return null;
  }
  return value;
}

export async function PATCH(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const tenantId = resolveTenantFromRequest(request);
  const auth = await requireApiRole(request, tenantId, INVENTORY_ROLES);
  if (auth.error) return auth.error;
  const { id } = await params;
  const documentId = id.trim();
  if (!documentId) {
    return NextResponse.json({ error: "ID inválido." }, { status: 400, headers: NO_STORE });
  }
  if (!isFirestoreConfigured()) {
    return NextResponse.json(
      { ok: false, error: "Firestore no configurado" },
      { status: 503, headers: NO_STORE },
    );
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json({ error: "JSON inválido." }, { status: 400 });
  }
  const input = (body ?? {}) as Record<string, unknown>;
  const stock = numberField(input.stock);
  const minStock =
    input.minStock === undefined ? null : numberField(input.minStock);
  if (stock === null || (input.minStock !== undefined && minStock === null)) {
    return NextResponse.json(
      { error: "stock y minStock deben ser números no negativos." },
      { status: 400 },
    );
  }

  try {
    const existing = await getDocument<Record<string, unknown>>(
      tenantPath(tenantId, "ingredients"),
      documentId,
      0,
    );
    const now = new Date().toISOString();
    if (!existing) {
      // El ID de la URL es el ID canónico del ingrediente. `createDocument`
      // generaría un ID aleatorio y las recetas dejarían de encontrarlo.
      await setDocument(tenantPath(tenantId, "ingredients"), documentId, {
        name: typeof input.name === "string" ? input.name : documentId,
        unit: typeof input.unit === "string" ? input.unit : "g",
        stock,
        minStock: minStock ?? 0,
        updatedAt: now,
        ...(typeof input.updatedBy === "string" && input.updatedBy.trim()
          ? { updatedBy: input.updatedBy.trim() }
          : {}),
      });
    } else {
      const patch: Record<string, unknown> = { stock, updatedAt: now };
      if (minStock !== null) patch.minStock = minStock;
      if (typeof input.updatedBy === "string" && input.updatedBy.trim()) {
        patch.updatedBy = input.updatedBy.trim();
      }
      await setDocument(
        tenantPath(tenantId, "ingredients"),
        documentId,
        patch,
      );
    }
    let updatedMenuItems: string[] = [];
    try {
      updatedMenuItems = await syncMenuStatusesFromStock(tenantId);
    } catch (error) {
      console.error("[api/ingredients] No se pudo reconciliar el menú:", error);
    }
    return NextResponse.json({
      ok: true,
      tenantId,
      id: documentId,
      stock,
      updatedMenuItems,
    });
  } catch (error) {
    console.error("[api/ingredients] PATCH", error);
    return NextResponse.json(
      { error: "No se pudo guardar el ingrediente." },
      { status: 500 },
    );
  }
}

export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const tenantId = resolveTenantFromRequest(request);
  const auth = await requireApiRole(request, tenantId, INVENTORY_ROLES);
  if (auth.error) return auth.error;
  const { id } = await params;
  const documentId = id.trim();
  if (!documentId) {
    return NextResponse.json({ error: "ID inválido." }, { status: 400, headers: NO_STORE });
  }
  if (!isFirestoreConfigured()) {
    return NextResponse.json(
      { ok: false, error: "Firestore no configurado" },
      { status: 503, headers: NO_STORE },
    );
  }
  try {
    await deleteDocument(tenantPath(tenantId, "ingredients"), documentId);
    let updatedMenuItems: string[] = [];
    try {
      updatedMenuItems = await syncMenuStatusesFromStock(tenantId);
    } catch (error) {
      console.error("[api/ingredients] No se pudo reconciliar el menú:", error);
    }
    return NextResponse.json({
      ok: true,
      tenantId,
      id: documentId,
      updatedMenuItems,
    });
  } catch (error) {
    console.error("[api/ingredients] DELETE", error);
    return NextResponse.json(
      { error: "No se pudo borrar el ingrediente." },
      { status: 500 },
    );
  }
}
