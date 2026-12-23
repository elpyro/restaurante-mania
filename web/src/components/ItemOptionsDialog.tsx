import { useEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { X } from "lucide-react";
import { useCart } from "./CartProvider";
import { cartLineId } from "@/lib/cart";
import { formatCOP } from "@/lib/format";
import { safeEmoji } from "@/lib/safe-emoji";
import type { MenuItem, MenuOptionGroup, SelectedOption } from "@/lib/types";

interface Props {
  item: Pick<MenuItem, "id" | "name" | "emoji" | "optionGroups" | "price">;
  initialSelection?: SelectionState;
  onSelectionChange?: (selection: SelectionState) => void;
  onAdd: (selectedOptions: SelectedOption[]) => void;
  onClose: () => void;
}

export type SelectionState = Record<string, string[]>;

function isGroupRequired(group: MenuOptionGroup): boolean {
  if (typeof group.required === "boolean") return group.required;
  return (group.minSelect ?? 0) > 0;
}

function minFor(group: MenuOptionGroup): number {
  if (typeof group.minSelect === "number") return Math.max(0, group.minSelect);
  return isGroupRequired(group) ? 1 : 0;
}

function maxFor(group: MenuOptionGroup): number {
  if (typeof group.maxSelect === "number") return Math.max(1, group.maxSelect);
  return 1;
}

function buildSelectedOptions(
  groups: MenuOptionGroup[],
  state: SelectionState,
): SelectedOption[] {
  const result: SelectedOption[] = [];
  for (const group of groups) {
    const chosen = state[group.id] ?? [];
    for (const optionId of chosen) {
      const option = (group.options ?? []).find((o) => o.id === optionId);
      if (!option) continue;
      result.push({
        groupId: group.id,
        groupName: group.name,
        optionId: option.id,
        optionName: option.name,
        priceDelta: Number(option.priceDelta ?? 0) || 0,
      });
    }
  }
  return result;
}

function buildInitialSelection(groups: MenuOptionGroup[], initial?: SelectionState): SelectionState {
  const state: SelectionState = {};
  for (const group of groups) {
    const allowed = new Set((group.options ?? []).map((o) => o.id));
    const seeded = (initial?.[group.id] ?? []).filter((id) => allowed.has(id));
    state[group.id] = seeded;
  }
  return state;
}

export function ItemOptionsDialog({ item, initialSelection, onSelectionChange, onAdd, onClose }: Props) {
  const { lines, setQuantity } = useCart();
  const groups = useMemo(
    () => (item.optionGroups ?? []).filter((g) => (g.options?.length ?? 0) > 0),
    [item.optionGroups],
  );
  const [selection, setSelection] = useState<SelectionState>(() => buildInitialSelection(groups, initialSelection));
  const confirmRef = useRef<HTMLButtonElement>(null);

  function updateSelection(next: SelectionState | ((current: SelectionState) => SelectionState)) {
    setSelection((current) => {
      const resolved = typeof next === "function" ? next(current) : next;
      onSelectionChange?.(resolved);
      return resolved;
    });
  }

  useEffect(() => {
    confirmRef.current?.focus();
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [onClose]);

  function toggle(group: MenuOptionGroup, optionId: string) {
    const max = maxFor(group);
    updateSelection((current) => {
      const currentValues = current[group.id] ?? [];
      const exists = currentValues.includes(optionId);
      if (exists) {
        return { ...current, [group.id]: currentValues.filter((v) => v !== optionId) };
      }
      if (max <= 1) {
        return { ...current, [group.id]: [optionId] };
      }
      if (currentValues.length >= max) return current;
      return { ...current, [group.id]: [...currentValues, optionId] };
    });
  }

  const missingRequired = groups.filter((group) => {
    const count = (selection[group.id] ?? []).length;
    return count < minFor(group);
  });

  const selectedOptions = buildSelectedOptions(groups, selection);
  const priceDelta = selectedOptions.reduce((sum, o) => sum + (o.priceDelta || 0), 0);
  const totalPrice = item.price + priceDelta;
  const canConfirm = missingRequired.length === 0;

  const addedLines = lines.filter((line) => line.menuItemId === item.id);

  function handleAdd() {
    if (!canConfirm) return;
    onAdd(selectedOptions);
    confirmRef.current?.focus();
  }

  const dialog = (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-ink/60 p-4"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="item-options-title"
        className="max-h-[calc(100vh-2rem)] w-full max-w-md overflow-y-auto rounded-3xl bg-surface-raised p-6 shadow-2xl"
      >
        <div className="flex items-start justify-between gap-3">
          <div>
            <p className="text-3xl" aria-hidden="true">{safeEmoji(item.emoji)}</p>
            <h2 id="item-options-title" className="mt-2 font-display text-xl font-bold text-ink">
              {item.name}
            </h2>
            <p className="mt-1 text-sm text-ink-muted">
              Elige las opciones y agrega al carrito. Puedes agregar más de uno.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Cerrar"
            className="grid h-9 w-9 shrink-0 place-items-center rounded-full text-ink-muted transition hover:bg-surface-muted hover:text-ink"
          >
            <X size={18} aria-hidden />
          </button>
        </div>

        <div className="mt-5 space-y-5">
          {groups.map((group) => {
            const max = maxFor(group);
            const required = isGroupRequired(group);
            const chosen = selection[group.id] ?? [];
            return (
              <fieldset key={group.id}>
                <legend className="flex w-full items-center justify-between gap-2">
                  <span className="text-sm font-semibold text-ink">{group.name}</span>
                  <span className={`rounded-full px-2 py-0.5 text-[11px] font-semibold ${
                    required ? "bg-brand-50 text-brand-800" : "bg-surface-muted text-ink-muted"
                  }`}>
                    {required ? "Obligatorio" : "Opcional"}
                    {max > 1 ? ` (máx. ${max})` : ""}
                  </span>
                </legend>
                <div className="mt-2 grid gap-2">
                  {(group.options ?? []).filter((o) => o.available !== false).map((option) => {
                    const checked = chosen.includes(option.id);
                    const inputType = max <= 1 ? "radio" : "checkbox";
                    const delta = Number(option.priceDelta ?? 0) || 0;
                    return (
                      <label
                        key={option.id}
                        className={`flex cursor-pointer items-center justify-between gap-3 rounded-xl border px-3 py-3 text-sm transition ${
                          checked
                            ? "border-brand bg-brand-50 ring-1 ring-brand-100"
                            : "border-line hover:border-brand-300 hover:bg-surface-muted"
                        }`}
                      >
                        <span className="flex items-center gap-3">
                          <input
                            type={inputType}
                            name={`opt-${group.id}`}
                            checked={checked}
                            onChange={() => toggle(group, option.id)}
                            className="h-4 w-4 accent-brand"
                          />
                          <span className="font-medium text-ink">{option.name}</span>
                        </span>
                        {delta !== 0 ? (
                          <span className="text-xs font-semibold text-ink-muted">
                            {delta > 0 ? `+ ${formatCOP(delta)}` : `- ${formatCOP(Math.abs(delta))}`}
                          </span>
                        ) : null}
                      </label>
                    );
                  })}
                </div>
              </fieldset>
            );
          })}
        </div>

        {!canConfirm ? (
          <p className="mt-4 text-xs font-medium text-brand-strong">
            Selecciona una opción para continuar.
          </p>
        ) : null}

        {addedLines.length > 0 ? (
          <div className="mt-4 rounded-2xl border border-line bg-surface-muted/50 p-3">
            <p className="text-xs font-semibold uppercase tracking-wide text-ink-muted">Agregados</p>
            <ul className="mt-2 space-y-1.5">
              {addedLines.map((line) => {
                const key = cartLineId(line.menuItemId, line.selectedOptions);
                const label = (line.selectedOptions ?? []).map((o) => o.optionName).join(", ") || line.name;
                const unit = line.price;
                return (
                  <li key={key} className="flex items-center justify-between gap-3 text-sm">
                    <span className="min-w-0 text-ink">
                      <span className="font-semibold">{line.quantity}x</span> {label}
                    </span>
                    <span className="flex shrink-0 items-center gap-2">
                      <span className="whitespace-nowrap font-medium text-ink-muted">
                        {formatCOP(unit * line.quantity)}
                      </span>
                      <button
                        type="button"
                        aria-label={`Quitar uno de ${label}`}
                        onClick={() => setQuantity(key, line.quantity - 1)}
                        className="grid h-7 w-7 place-items-center rounded-full text-ink-muted transition hover:bg-red-50 hover:text-red-600"
                      >
                        <X size={14} aria-hidden />
                      </button>
                    </span>
                  </li>
                );
              })}
            </ul>
          </div>
        ) : null}

        <div className="mt-6 flex items-center gap-3">
          <button
            type="button"
            onClick={onClose}
            className="inline-flex flex-1 items-center justify-center rounded-full border border-line px-4 py-2.5 text-sm font-semibold text-ink-soft transition hover:bg-surface-muted"
          >
            {addedLines.length > 0 ? "Listo" : "Cancelar"}
          </button>
          <button
            ref={confirmRef}
            type="button"
            disabled={!canConfirm}
            onClick={handleAdd}
            className="inline-flex flex-1 items-center justify-center rounded-full bg-brand px-4 py-2.5 text-sm font-semibold text-white transition hover:bg-brand-strong disabled:cursor-not-allowed disabled:opacity-50"
          >
            Agregar · {formatCOP(totalPrice)}
          </button>
        </div>
      </div>
    </div>
  );

  if (typeof document === "undefined") return null;
  return createPortal(dialog, document.body);
}

export function hasOptionGroups(item: Pick<MenuItem, "optionGroups">): boolean {
  return (item.optionGroups ?? []).some((group) =>
    (group.options ?? []).some((o) => o.available !== false),
  );
}

export function hasRequiredOptionGroups(item: Pick<MenuItem, "optionGroups">): boolean {
  return (item.optionGroups ?? []).some((group) => {
    const hasOptions = (group.options ?? []).some((o) => o.available !== false);
    if (!hasOptions) return false;
    return isGroupRequired(group);
  });
}
