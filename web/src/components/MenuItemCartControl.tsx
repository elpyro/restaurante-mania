"use client";

import { useState } from "react";
import { Minus, Plus, ShoppingCart } from "lucide-react";
import { useCart } from "./CartProvider";
import { ItemOptionsDialog, hasOptionGroups, hasRequiredOptionGroups, type SelectionState } from "./ItemOptionsDialog";
import { cartLineId } from "@/lib/cart";
import { formatCOP } from "@/lib/format";
import type { MenuItem } from "@/lib/types";

interface Props {
  item: Pick<
    MenuItem,
    "id" | "name" | "price" | "emoji" | "imageUrl" | "status" | "maxServings" | "optionGroups"
  >;
}

export function MenuItemCartControl({ item }: Props) {
  const { add, setQuantity, lines } = useCart();
  const [showOptions, setShowOptions] = useState(false);
  const [lastSelection, setLastSelection] = useState<SelectionState | undefined>(undefined);

  const hasRequiredOptions = hasRequiredOptionGroups(item);
  const hasOptionalOptions = hasOptionGroups(item) && !hasRequiredOptions;
  const hasOptions = hasRequiredOptions; // flujo principal (obligatorias)
  const matchingLines = lines.filter((l) => l.menuItemId === item.id);
  const qty = matchingLines.reduce((sum, l) => sum + l.quantity, 0);
  // Para items sin opciones (o solo opcionales) flujo normal; obligatorias abren selector.
  const singleLine = !hasOptions ? matchingLines[0] : undefined;
  const displayQty = qty > 0 ? qty : 1;
  const unavailable = item.status === "unavailable";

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
      <div className="flex items-center justify-between gap-2">
        <p className="whitespace-nowrap text-sm font-bold text-brand-strong sm:text-base">
          {formatCOP(item.price * displayQty)}
          {(hasOptions || hasOptionalOptions) && qty === 0 ? (
            <span className="ml-1 text-[11px] font-medium text-ink-muted">desde</span>
          ) : null}
        </p>

        <div className="flex items-center gap-1.5">
          {hasOptionalOptions && !unavailable ? (
            <button
              type="button"
              onClick={() => setShowOptions(true)}
              className="inline-flex items-center justify-center rounded-full border border-line bg-surface-raised px-2.5 py-2 text-xs font-semibold text-ink-soft transition hover:bg-brand-50 active:scale-[0.98]"
            >
              Opciones
            </button>
          ) : null}
          {qty > 0 && !hasOptions ? (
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
              {unavailable ? "No disponible" : hasOptions && qty > 0 ? `Agregar (${qty})` : "Agregar"}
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
