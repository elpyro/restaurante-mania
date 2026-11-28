import { NextResponse } from "next/server";

import {
  AdminUnavailableError,
  verifyAdminIdToken,
  type AdminIdentity,
} from "@/lib/firebase/admin";

const NO_STORE = { "Cache-Control": "no-store" } as const;

export type ApiAuthOk = { identity: AdminIdentity; error?: never };
export type ApiAuthFail = { identity?: never; error: NextResponse };
export type ApiAuthResult = ApiAuthOk | ApiAuthFail;

function errorResponse(message: string, status: number): NextResponse {
  return NextResponse.json({ error: message }, { status, headers: NO_STORE });
}

/**
 * Verifica el Bearer token y que el rol del usuario pertenezca al conjunto
 * permitido dentro del tenant. Retorna 401/403/503 con el mismo formato que
 * las rutas administrativas existentes.
 */
export async function requireApiRole(
  request: Request,
  tenantId: string,
  allowedRoles: ReadonlySet<string>,
  forbiddenMessage = "No tienes permisos para esta acción.",
): Promise<ApiAuthResult> {
  const authorization = request.headers.get("authorization") ?? "";
  const match = /^Bearer\s+(\S+)$/i.exec(authorization);
  if (!match) {
    return {
      error: errorResponse("Se requiere Authorization: Bearer <idToken>.", 401),
    };
  }

  try {
    const identity = await verifyAdminIdToken(match[1]!, tenantId);
    const role = typeof identity.role === "string" ? identity.role : "";
    if (!allowedRoles.has(role)) {
      return { error: errorResponse(forbiddenMessage, 403) };
    }
    // No aceptar autorización cross-tenant basada solo en claim global.
    if (identity.roleSource === "none") {
      return { error: errorResponse(forbiddenMessage, 403) };
    }
    return { identity };
  } catch (error) {
    if (error instanceof AdminUnavailableError) {
      return {
        error: errorResponse(
          "La verificación de identidad no está disponible.",
          503,
        ),
      };
    }
    return { error: errorResponse("Token inválido o expirado.", 401) };
  }
}

export const ADMIN_ROLES = new Set(["admin"]);
export const STAFF_ROLES = new Set(["admin", "cashier", "waiter", "cook"]);
export const ORDER_READ_ROLES = new Set(["admin", "cashier", "waiter", "cook"]);
export const ORDER_WRITE_ROLES = new Set(["admin", "cashier", "waiter"]);
export const INVENTORY_ROLES = new Set(["admin", "cook"]);
export const CASH_SHIFT_ROLES = new Set(["admin", "cashier"]);
