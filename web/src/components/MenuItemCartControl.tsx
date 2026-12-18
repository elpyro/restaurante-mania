"use client";

import { Minus, Plus, ShoppingCart } from "lucide-react";
import { useCart } from "./CartProvider";
import { formatCOP } from "@/lib/format";
import type { MenuItem } from "@/lib/types";

interface Props {
  item: Pick<
    MenuItem,
    "id" | "name" | "price" | "emoji" | "imageUrl" | "status" | "maxServings"
  >;
}

export function MenuItemCartControl({ item }: Props) {
  const { add, setQuantity, lines } = useCart();

  const line = lines.find((l) => l.menuItemId === item.id);
  const qty = line?.quantity ?? 0;
  const displayQty = qty > 0 ? qty : 1;
  const unavailable = item.status === "unavailable";

  // maxServings desactivado en web (validación de stock se hace al confirmar).
  // Si se quiere restaurar límite por ingredientes en UI:
  // const max = item.maxServings ?? line?.maxServings ?? null;
  // const atMax = typeof max === "number" && qty >= max;

  function handleAdd() {
    add(item, 1);
  }

  function handleIncrease() {
    if (unavailable) return;
    if (qty <= 0) {
      handleAdd();
      return;
    }
    setQuantity(item.id, qty + 1);
  }

  function handleDecrease() {
    if (qty <= 0) return;
    setQuantity(item.id, qty - 1);
  }

  return (
    <div className="flex items-center justify-between gap-2">
      <p className="whitespace-nowrap text-sm font-bold text-brand-strong sm:text-base">
        {formatCOP(item.price * displayQty)}
      </p>

      {qty > 0 ? (
        <div
          className="inline-flex items-center rounded-full border border-line bg-surface-raised"
          role="group"
          aria-label={`Cantidad de ${item.name}`}
        >
          <button
            type="button"
            aria-label="Disminuir cantidad"
            onClick={handleDecrease}
            className="grid h-8 w-8 place-items-center rounded-full text-ink-soft transition hover:bg-brand-50 active:scale-[0.98]"
          >
            <Minus size={14} aria-hidden />
          </button>
          <span className="min-w-6 text-center text-sm font-bold tabular-nums text-ink">
            {qty}
          </span>
          <button
            type="button"
            aria-label="Aumentar cantidad"
            onClick={handleIncrease}
            disabled={unavailable}
            className="grid h-8 w-8 place-items-center rounded-full text-ink-soft transition hover:bg-brand-50 active:scale-[0.98] disabled:cursor-not-allowed disabled:text-ink-400"
          >
            <Plus size={14} aria-hidden />
          </button>
        </div>
      ) : (
        <button
          type="button"
          disabled={unavailable}
          onClick={handleAdd}
          className={`inline-flex items-center justify-center gap-1.5 rounded-full px-3 py-2 text-xs font-semibold transition sm:px-4 sm:text-sm ${
            unavailable
              ? "cursor-not-allowed bg-surface-muted text-ink-400"
              : "bg-brand text-white hover:bg-brand-strong active:scale-[0.98]"
          }`}
        >
          <ShoppingCart size={14} aria-hidden />
          {unavailable ? "No disponible" : "Agregar"}
        </button>
      )}
    </div>
  );
}
