"use client";

import { useEffect } from "react";
import { useSearchParams } from "next/navigation";
import { getClientTenantId, tenantStorageKey } from "@/lib/client-tenant";

const TABLE_INTENT_KEY_LEGACY = "rm_table_intent_v1";
const TABLE_INTENT_TTL_MS = 12 * 60 * 60 * 1000;

export type TableIntent = {
  mesa: number;
  createdAt: string;
};

function tableIntentKey(): string {
  return tenantStorageKey(getClientTenantId(), TABLE_INTENT_KEY_LEGACY);
}

function parseMesa(raw: string | null): number | null {
  if (!raw) return null;
  const value = Number(raw.trim());
  if (!Number.isInteger(value) || value < 1) return null;
  return value;
}

function readIntent(): TableIntent | null {
  try {
    const raw = window.sessionStorage.getItem(tableIntentKey());
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<TableIntent> | null;
    const mesa = typeof parsed?.mesa === "number" ? parsed.mesa : Number(parsed?.mesa);
    const createdAt = typeof parsed?.createdAt === "string" ? parsed.createdAt : "";
    const createdMs = Date.parse(createdAt);
    if (!Number.isInteger(mesa) || mesa < 1 || !createdAt || Number.isNaN(createdMs)) {
      window.sessionStorage.removeItem(tableIntentKey());
      return null;
    }
    if (Date.now() - createdMs > TABLE_INTENT_TTL_MS) {
      window.sessionStorage.removeItem(tableIntentKey());
      return null;
    }
    return { mesa, createdAt };
  } catch {
    try {
      window.sessionStorage.removeItem(tableIntentKey());
    } catch {
      /* ignore */
    }
    return null;
  }
}

export function clearTableIntent(): void {
  try {
    window.sessionStorage.removeItem(tableIntentKey());
  } catch {
    /* ignore */
  }
}

export function getValidTableIntent(maxTableCount: number, tableEnabled: boolean): TableIntent | null {
  if (!tableEnabled || maxTableCount < 1) {
    clearTableIntent();
    return null;
  }
  const intent = readIntent();
  if (!intent) return null;
  if (intent.mesa > maxTableCount) {
    clearTableIntent();
    return null;
  }
  return intent;
}

export function TableIntentCapture() {
  const searchParams = useSearchParams();

  useEffect(() => {
    const mesaParam = searchParams.get("mesa");
    if (mesaParam === null) {
      // Navegación normal: no crear intención; solo limpiar si expiró/inválida.
      readIntent();
      return;
    }
    const mesa = parseMesa(mesaParam);
    if (mesa === null) {
      clearTableIntent();
      return;
    }
    try {
      const intent: TableIntent = { mesa, createdAt: new Date().toISOString() };
      window.sessionStorage.setItem(tableIntentKey(), JSON.stringify(intent));
      window.dispatchEvent(new Event("rm-table-intent"));
    } catch {
      /* ignore */
    }
  }, [searchParams]);

  return null;
}
