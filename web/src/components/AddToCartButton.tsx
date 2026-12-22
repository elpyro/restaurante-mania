"use client";

import { useState } from "react";
import { CircleCheck, Plus } from "lucide-react";
import { useCart } from "./CartProvider";
import { ItemOptionsDialog, hasOptionGroups, hasRequiredOptionGroups, type SelectionState } from "./ItemOptionsDialog";
import { cartLineId } from "@/lib/cart";
import type { MenuItem, SelectedOption } from "@/lib/types";

interface Props {
  item: Pick<
    MenuItem,
    "id" | "name" | "price" | "emoji" | "imageUrl" | "status" | "maxServings" | "optionGroups"
  >;
  quantity?: number;
  className?: string;
  label?: string;
}

export function AddToCartButton({
  item,
  quantity = 1,
  className,
  label = "Agregar",
}: Props) {
  const { add, lines } = useCart();
  const [added, setAdded] = useState(false);
  const [limitedMsg, setLimitedMsg] = useState(false);
  const [showOptions, setShowOptions] = useState(false);
  const [lastSelection, setLastSelection] = useState<SelectionState | undefined>(undefined);
  const hasOptions = hasOptionGroups(item);
  const matching = lines.filter((l) => l.menuItemId === item.id);
  const totalQty = matching.reduce((sum, l) => sum + l.quantity, 0);
  const line = !hasOptions ? matching[0] : undefined;
  const max = item.maxServings ?? line?.maxServings ?? null;
  const atMax = !hasOptions && typeof max === "number" && (line?.quantity ?? 0) >= max;
  const disabled = item.status === "unavailable" || atMax;

  function doAdd(selectedOptions?: SelectedOption[]) {
    const result = add(item, quantity, selectedOptions);
    if (result.added) {
      setAdded(true);
      window.setTimeout(() => setAdded(false), 1400);
    } else if (result.limited || atMax) {
      setLimitedMsg(true);
      window.setTimeout(() => setLimitedMsg(false), 2200);
    }
  }

  return (
    <>
      <div className="inline-flex flex-col items-end gap-1">
        <button
          type="button"
          disabled={disabled}
          onClick={() => {
            if (hasOptions) {
              setShowOptions(true);
              return;
            }
            doAdd();
          }}
          className={
            className ??
            `inline-flex items-center justify-center gap-1.5 rounded-full px-4 py-2 text-sm font-semibold transition ${
              disabled
                ? "cursor-not-allowed bg-surface-muted text-ink-400"
                : added
                  ? "bg-accent text-white"
                  : "bg-brand text-white hover:bg-brand-strong active:scale-[0.98]"
            }`
          }
        >
          {item.status === "unavailable"
            ? "No disponible"
            : atMax
              ? "LÃ­mite por ingredientes"
              : added
                ? (
                  <>
                    <CircleCheck size={15} aria-hidden /> Â¡Agregado!
                  </>
                )
                : (
                  <>
                    <Plus size={15} aria-hidden /> {label}{hasOptions && totalQty > 0 ? ` (${totalQty})` : ""}
                  </>
                )}
        </button>
        {limitedMsg && !atMax ? (
          <span className="text-[11px] font-medium text-brand-strong">
            Sin ingredientes para mÃ¡s unidades
          </span>
        ) : null}
      </div>

      {showOptions ? (
        <ItemOptionsDialog
          item={item}
          onClose={() => setShowOptions(false)}
          onAdd={(selectedOptions) => {
            doAdd(selectedOptions);
          }}
        />
      ) : null}
    </>
  );
}

