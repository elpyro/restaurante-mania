import { NextResponse } from "next/server";
import { getDemoState } from "@/lib/demo-store";
import {
  isFirestoreConfigured,
  listDocuments,
  tenantPath,
} from "@/lib/firebase/rest";
import { getMenu } from "@/lib/menu";
import { STAFF_ROLES, requireApiRole } from "@/lib/api-auth";
import { resolveTenantFromRequest } from "@/lib/tenants";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const NO_STORE = { "Cache-Control": "no-store" } as const;

/** Estado de todos los platos, incluidos los agotados, para reconciliar la app. */
export async function GET(request: Request) {
  const tenantId = resolveTenantFromRequest(request);
  const auth = await requireApiRole(request, tenantId, STAFF_ROLES);
  if (auth.error) return auth.error;
  const menu = await getMenu(tenantId);

  type Detail = { manualStatus: string | null; statusReason: string | null };
  let details = new Map<string, Detail>();
  if (!isFirestoreConfigured()) {
    for (const item of getDemoState(tenantId).items) {
      const extra = item as typeof item & Partial<Detail>;
      details.set(item.id, {
        manualStatus: extra.manualStatus ?? null,
        statusReason: extra.statusReason ?? null,
      });
    }
  } else {
    // Evita segunda lectura completa: reutiliza datos que ya carg? getMenu().
    for (const item of menu.items as Array<typeof menu.items[number] & { manualStatus?: "unavailable" | null; statusReason?: "manual" | "ingredients" | null }>) {
      details.set(item.id, {
        manualStatus: item.manualStatus ?? null,
        statusReason: item.statusReason ?? null,
      });
    }
  }

  return NextResponse.json(
    {
      tenantId,
      items: menu.items.map((item) => ({
        id: item.id,
        status: item.status,
        manualStatus: details.get(item.id)?.manualStatus ?? null,
        statusReason: details.get(item.id)?.statusReason ?? null,
      })),
    },
    { headers: { "Cache-Control": "no-store" } },
  );
}
