"use client";

import { useEffect, useRef, useState } from "react";
import { useSearchParams } from "next/navigation";
import { UtensilsCrossed, X } from "lucide-react";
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
  if (typeof window !== "undefined") {
    window.dispatchEvent(new Event("rm-table-intent"));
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

/** Lee la intención de mesa almacenada sin validar contra config del restaurante. */
export function getStoredTableIntent(): TableIntent | null {
  if (typeof window === "undefined") return null;
  return readIntent();
}

export function appendTableIntent(path: string, mesa: number | null | undefined): string {
  if (!mesa || !Number.isInteger(mesa) || mesa < 1) return path;
  const hashIndex = path.indexOf("#");
  const hash = hashIndex >= 0 ? path.slice(hashIndex) : "";
  const base = hashIndex >= 0 ? path.slice(0, hashIndex) : path;
  const qIndex = base.indexOf("?");
  const pathname = qIndex >= 0 ? base.slice(0, qIndex) : base;
  const query = qIndex >= 0 ? base.slice(qIndex + 1) : "";
  const params = new URLSearchParams(query);
  params.set("mesa", String(mesa));
  const qs = params.toString();
  return `${pathname}${qs ? `?${qs}` : ""}${hash}`;
}

export function useTableIntentMesa(): number | null {
  const [mesa, setMesa] = useState<number | null>(null);

  useEffect(() => {
    const sync = () => {
      const intent = readIntent();
      setMesa(intent?.mesa ?? null);
    };
    sync();
    window.addEventListener("rm-table-intent", sync);
    window.addEventListener("storage", sync);
    return () => {
      window.removeEventListener("rm-table-intent", sync);
      window.removeEventListener("storage", sync);
    };
  }, []);

  return mesa;
}

export function TableIntentCapture() {
  const searchParams = useSearchParams();
  const [toastMesa, setToastMesa] = useState<number | null>(null);
  const lastToastMesaRef = useRef<number | null>(null);
  const hideTimerRef = useRef<number | null>(null);

  const showToast = (mesa: number) => {
    if (lastToastMesaRef.current === mesa) return;
    lastToastMesaRef.current = mesa;
    setToastMesa(mesa);
    if (hideTimerRef.current) window.clearTimeout(hideTimerRef.current);
    hideTimerRef.current = window.setTimeout(() => setToastMesa(null), 7000);
  };

  useEffect(() => {
    return () => {
      if (hideTimerRef.current) window.clearTimeout(hideTimerRef.current);
    };
  }, []);

  useEffect(() => {
    const mesaParam = searchParams.get("mesa");
    if (mesaParam !== null) {
      const mesa = parseMesa(mesaParam);
      if (mesa === null) {
        clearTableIntent();
        return;
      }
      try {
        const intent: TableIntent = { mesa, createdAt: new Date().toISOString() };
        window.sessionStorage.setItem(tableIntentKey(), JSON.stringify(intent));
        window.dispatchEvent(new Event("rm-table-intent"));
        showToast(mesa);
      } catch {
        /* ignore */
      }
      return;
    }

    // Navegación normal: si ya hay intención válida, mostrar toast al abrir.
    const existing = readIntent();
    if (existing) {
      showToast(existing.mesa);
    }
  }, [searchParams]);

  if (!toastMesa) return null;

  return (
    <div
      className="pointer-events-none fixed inset-x-0 top-[4.75rem] z-30 flex justify-center px-4 sm:justify-end sm:px-6"
      role="status"
      aria-live="polite"
    >
      <div className="pointer-events-auto flex w-full max-w-xs items-center gap-2.5 rounded-xl border border-brand-100 bg-white/90 px-3 py-2 shadow-sm backdrop-blur">
        <span className="grid h-8 w-8 shrink-0 place-items-center rounded-lg bg-brand-50 text-brand-strong">
          <UtensilsCrossed size={16} aria-hidden />
        </span>
        <div className="min-w-0 flex-1">
          <p className="text-[10px] font-semibold uppercase tracking-[0.14em] text-brand-strong/80">
            Pedido en mesa
          </p>
          <p className="truncate text-sm font-semibold text-ink">
            Mesa {toastMesa}
          </p>
        </div>
        <button
          type="button"
          onClick={() => setToastMesa(null)}
          className="grid h-7 w-7 shrink-0 place-items-center rounded-full text-ink-muted transition hover:bg-brand-50 hover:text-ink"
          aria-label="Cerrar aviso de mesa"
        >
          <X size={14} aria-hidden />
        </button>
      </div>
    </div>
  );
}
