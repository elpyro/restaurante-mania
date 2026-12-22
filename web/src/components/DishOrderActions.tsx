"use client";

import { useState } from "react";
import { MessageCircle, Minus, Plus, ShoppingCart } from "lucide-react";
import { useCart } from "./CartProvider";
import { ItemOptionsDialog, hasOptionGroups, hasRequiredOptionGroups, type SelectionState } from "./ItemOptionsDialog";
import { cartLineId } from "@/lib/cart";
import { formatCOP } from "@/lib/format";
import { whatsappUrl } from "@/lib/site";
import type { MenuItem } from "@/lib/types";

interface Props {
  item: Pick<
    MenuItem,
    "id" | "name" | "price" | "emoji" | "imageUrl" | "status" | "maxServings" | "optionGroups"
  >;
  whatsapp: string;
  restaurantName: string;
}

export function DishOrderActions({ item, whatsapp, restaurantName }: Props) {
  const { add, setQuantity, lines } = useCart();
  const [showOptions, setShowOptions] = useState(false);
  const [lastSelection, setLastSelection] = useState<SelectionState | undefined>(undefined);

  const hasRequiredOptions = hasRequiredOptionGroups(item);
  const hasOptionalOptions = hasOptionGroups(item) && !hasRequiredOptions;
  const hasOptions = hasRequiredOptions; // flujo principal (obligatorias)
  const matchingLines = lines.filter((l) => l.menuItemId === item.id);
  const qty = matchingLines.reduce((sum, l) => sum + l.quantity, 0);
  const singleLine = !hasOptions ? matchingLines[0] : undefined;
  const displayQty = qty > 0 ? qty : 1;
  const unavailable = item.status === "unavailable";

  const waMessage = `Quiero ${item.name}: ${displayQty}`;
  const waHref = whatsappUrl(waMessage, whatsapp, restaurantName);
  const multipliedPrice = formatCOP(item.price * displayQty);

  function handleAdd() {
    if (unavailable) return;
    if (hasOptions) {
      setShowOptions(true);
      return;
    }
    add(item, 1);
  }

  function handleIncrease() {
    if (unavailable) return;
    if (hasOptions) {
      setShowOptions(true);
      return;
    }
    if (!singleLine) {
      add(item, 1);
      return;
    }
    setQuantity(cartLineId(singleLine.menuItemId, singleLine.selectedOptions), singleLine.quantity + 1);
  }

  function handleDecrease() {
    if (!singleLine || singleLine.quantity <= 0) return;
    setQuantity(cartLineId(singleLine.menuItemId, singleLine.selectedOptions), singleLine.quantity - 1);
  }

  return (
    <>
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

        <div className="order-2 flex shrink-0 items-center justify-end gap-2 sm:order-3">
          {hasOptionalOptions && !unavailable ? (
            <button
              type="button"
              onClick={() => setShowOptions(true)}
              className="inline-flex items-center justify-center rounded-full border border-line bg-surface-raised px-4 py-3 text-sm font-semibold text-ink-soft transition hover:bg-brand-50 active:scale-[0.98]"
            >
              Opciones
            </button>
          ) : null}
          {qty > 0 && !hasOptions ? (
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
              {unavailable ? "No disponible" : hasOptions && qty > 0 ? `Agregar otro (${qty})` : "Agregar al carrito"}
            </button>
          )}
        </div>
      </div>

      {showOptions ? (
        <ItemOptionsDialog
          item={item}
          initialSelection={lastSelection}
          onSelectionChange={setLastSelection}
          onClose={() => setShowOptions(false)}
          onAdd={(selectedOptions) => {
            add(item, 1, selectedOptions);
          }}
        />
      ) : null}
    </>
  );
}
