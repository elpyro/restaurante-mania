"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import {
  addLine,
  adjustLinesForStock,
  cartCount,
  cartLineId,
  cartTotals,
  isValidCartLine,
  removeLine,
  updateQuantity,
  type StockAdjustment,
} from "@/lib/cart";
import type { CartLine, CartTotals, MenuItem, SelectedOption } from "@/lib/types";
import { getClientTenantId, tenantStorageKey } from "@/lib/client-tenant";

function storageKey(): string {
  return tenantStorageKey(getClientTenantId(), "rm_cart_v1");
}

interface CartContextValue {
  lines: CartLine[];
  count: number;
  totals: CartTotals;
  ready: boolean;
  add: (
    item: Pick<MenuItem, "id" | "name" | "price" | "emoji" | "imageUrl"> & {
      maxServings?: number | null;
    },
    quantity?: number,
    selectedOptions?: SelectedOption[],
  ) => { added: boolean; limited: boolean; lineId: string };
  setQuantity: (lineId: string, quantity: number) => void;
  remove: (lineId: string) => void;
  adjustForStock: (adjustments: StockAdjustment[]) => void;
  clear: () => void;
}

const CartContext = createContext<CartContextValue | null>(null);

function readStorage(): CartLine[] {
  if (typeof window === "undefined") return [];
  try {
    const raw = window.localStorage.getItem(storageKey());
    if (!raw) return [];
    const parsed: unknown = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.filter(isValidCartLine) : [];
  } catch {
    return [];
  }
}

export function CartProvider({ children }: { children: ReactNode }) {
  const [lines, setLines] = useState<CartLine[]>([]);
  const [ready, setReady] = useState(false);
  const linesRef = useRef<CartLine[]>([]);

  useEffect(() => {
    setLines(readStorage());
    setReady(true);
  }, []);

  useEffect(() => {
    linesRef.current = lines;
    if (!ready) return;
    try {
      window.localStorage.setItem(storageKey(), JSON.stringify(lines));
    } catch {
      /* almacenamiento lleno o bloqueado */
    }
  }, [lines, ready]);

  const add = useCallback(
    (
      item: Pick<MenuItem, "id" | "name" | "price" | "emoji" | "imageUrl"> & {
        maxServings?: number | null;
      },
      quantity = 1,
      selectedOptions?: SelectedOption[],
    ) => {
      const current = linesRef.current;
      const next = addLine(current, item, quantity, selectedOptions);
      const added = next !== current;
      const key = cartLineId(item.id, selectedOptions);
      const line = next.find((l) => cartLineId(l.menuItemId, l.selectedOptions) === key);
      const max = line?.maxServings ?? item.maxServings ?? null;
      const limited = typeof max === "number" && (line?.quantity ?? 0) >= max;
      if (added) setLines(next);
      return { added, limited, lineId: key };
    },
    [],
  );

  const setQuantity = useCallback((lineId: string, quantity: number) => {
    setLines((current) => updateQuantity(current, lineId, quantity));
  }, []);

  const remove = useCallback((lineId: string) => {
    setLines((current) => removeLine(current, lineId));
  }, []);

  const adjustForStock = useCallback((adjustments: StockAdjustment[]) => {
    setLines((current) => adjustLinesForStock(current, adjustments));
  }, []);

  const clear = useCallback(() => setLines([]), []);

  const totals = useMemo(() => cartTotals(lines), [lines]);

  const value = useMemo<CartContextValue>(
    () => ({
      lines,
      count: cartCount(lines),
      totals,
      ready,
      add,
      setQuantity,
      remove,
      adjustForStock,
      clear,
    }),
    [lines, totals, ready, add, setQuantity, remove, adjustForStock, clear],
  );

  return <CartContext.Provider value={value}>{children}</CartContext.Provider>;
}

export function useCart(): CartContextValue {
  const context = useContext(CartContext);
  if (!context) throw new Error("useCart debe usarse dentro de CartProvider");
  return context;
}
