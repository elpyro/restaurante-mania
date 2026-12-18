"use client";

import { MessageCircle, Minus, Plus, ShoppingCart } from "lucide-react";
import { useCart } from "./CartProvider";
import { formatCOP } from "@/lib/format";
import { whatsappUrl } from "@/lib/site";
import type { MenuItem } from "@/lib/types";

interface Props {
  item: Pick<
    MenuItem,
    "id" | "name" | "price" | "emoji" | "imageUrl" | "status" | "maxServings"
  >;
  whatsapp: string;
  restaurantName: string;
}

export function DishOrderActions({ item, whatsapp, restaurantName }: Props) {
  const { add, setQuantity, lines } = useCart();

  const line = lines.find((l) => l.menuItemId === item.id);
  const qty = line?.quantity ?? 0;
  const displayQty = qty > 0 ? qty : 1;
  const unavailable = item.status === "unavailable";

  // maxServings desactivado en web (validación de stock se hace al confirmar).
  // Si se quiere restaurar límite por ingredientes en UI:
  // const max = item.maxServings ?? line?.maxServings ?? null;
  // const atMax = typeof max === "number" && qty >= max;

  const waMessage = `Quiero ${item.name}: ${displayQty}`;
  const waHref = whatsappUrl(waMessage, whatsapp, restaurantName);
  const multipliedPrice = formatCOP(item.price * displayQty);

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
    <div className="mt-4 flex flex-wrap items-center gap-3 sm:flex-nowrap sm:justify-between">
      <a
        href={waHref}
        target="_blank"
        rel="noopener noreferrer"
        className="btn-secondary order-3 w-full justify-center sm:order-1 sm:w-auto"
      >
        <MessageCircle size={16} aria-hidden /> Pedir por WhatsApp
      </a>

      <div className="order-1 flex min-w-0 flex-1 items-center justify-center gap-2 text-center sm:order-2 sm:flex-none">
        <span className="text-xs font-medium text-ink-muted">Total</span>
        <span className="text-lg font-bold text-brand-strong">{multipliedPrice}</span>
      </div>

      <div className="order-2 flex shrink-0 justify-end sm:order-3">
        {qty > 0 ? (
          <div
            className="inline-flex items-center rounded-full border border-line bg-surface-raised shadow-sm"
            role="group"
            aria-label={`Cantidad de ${item.name}`}
          >
            <button
              type="button"
              aria-label="Disminuir cantidad"
              onClick={handleDecrease}
              className="grid h-11 w-11 place-items-center rounded-full text-ink-soft transition hover:bg-brand-50 active:scale-[0.98]"
            >
              <Minus size={18} aria-hidden />
            </button>
            <span className="min-w-10 text-center text-base font-bold tabular-nums text-ink">
              {qty}
            </span>
            <button
              type="button"
              aria-label="Aumentar cantidad"
              onClick={handleIncrease}
              disabled={unavailable}
              className="grid h-11 w-11 place-items-center rounded-full text-ink-soft transition hover:bg-brand-50 active:scale-[0.98] disabled:cursor-not-allowed disabled:text-ink-400"
            >
              <Plus size={18} aria-hidden />
            </button>
          </div>
        ) : (
          <button
            type="button"
            disabled={unavailable}
            onClick={handleAdd}
            className={`inline-flex items-center justify-center gap-2 rounded-full px-5 py-3 text-sm font-semibold transition ${
              unavailable
                ? "cursor-not-allowed bg-surface-muted text-ink-400"
                : "bg-brand text-white hover:bg-brand-strong active:scale-[0.98]"
            }`}
          >
            <ShoppingCart size={16} aria-hidden />
            {unavailable ? "No disponible" : "Agregar al carrito"}
          </button>
        )}
      </div>
    </div>
  );
}

