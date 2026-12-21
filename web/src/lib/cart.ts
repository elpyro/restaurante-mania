import type { CartLine, CartTotals, MenuItem, SelectedOption } from "./types";

export const TAX_RATE = 0;

function clampQty(quantity: number, maxServings?: number | null): number {
  const hardMax =
    typeof maxServings === "number" && Number.isFinite(maxServings)
      ? Math.max(0, Math.floor(maxServings))
      : 99;
  return Math.min(99, hardMax, Math.max(0, Math.floor(quantity)));
}

export function optionsSignature(selectedOptions?: SelectedOption[] | null): string {
  if (!selectedOptions || selectedOptions.length === 0) return "";
  return [...selectedOptions]
    .map((o) => `${o.groupId}=${o.optionId}`)
    .sort()
    .join("|");
}

export function cartLineId(menuItemId: string, selectedOptions?: SelectedOption[] | null): string {
  const sig = optionsSignature(selectedOptions);
  return sig ? `${menuItemId}::${sig}` : menuItemId;
}

export function lineMatchesId(line: CartLine, lineId: string): boolean {
  return cartLineId(line.menuItemId, line.selectedOptions) === lineId;
}

export function selectedOptionsLabel(selectedOptions?: SelectedOption[] | null): string {
  if (!selectedOptions || selectedOptions.length === 0) return "";
  return selectedOptions.map((o) => o.optionName).join(", ");
}

export function selectedOptionsPriceDelta(selectedOptions?: SelectedOption[] | null): number {
  if (!selectedOptions || selectedOptions.length === 0) return 0;
  return selectedOptions.reduce((sum, o) => sum + (Number(o.priceDelta) || 0), 0);
}

type AddLineItem = Pick<MenuItem, "id" | "name" | "price" | "emoji" | "imageUrl"> & {
  maxServings?: number | null;
};

export function addLine(
  lines: CartLine[],
  item: AddLineItem,
  quantity = 1,
  selectedOptions?: SelectedOption[],
): CartLine[] {
  if (quantity <= 0) return lines;
  const normalizedOptions =
    selectedOptions && selectedOptions.length > 0 ? [...selectedOptions] : undefined;
  const key = cartLineId(item.id, normalizedOptions);
  const existing = lines.find((line) => lineMatchesId(line, key));
  const maxServings = item.maxServings ?? existing?.maxServings ?? null;
  const unitPrice = item.price + selectedOptionsPriceDelta(normalizedOptions);
  if (existing) {
    const nextQty = clampQty(existing.quantity + quantity, maxServings);
    if (nextQty === existing.quantity) return lines;
    return lines.map((line) =>
      lineMatchesId(line, key)
        ? { ...line, quantity: nextQty, maxServings, price: unitPrice }
        : line,
    );
  }
  const nextQty = clampQty(quantity, maxServings);
  if (nextQty <= 0) return lines;
  return [
    ...lines,
    {
      menuItemId: item.id,
      name: item.name,
      price: unitPrice,
      quantity: nextQty,
      emoji: item.emoji,
      imageUrl: item.imageUrl,
      maxServings,
      ...(normalizedOptions ? { selectedOptions: normalizedOptions } : {}),
    },
  ];
}

export function updateQuantity(
  lines: CartLine[],
  lineId: string,
  quantity: number,
  maxServings?: number | null,
): CartLine[] {
  if (quantity <= 0) return removeLine(lines, lineId);
  return lines.map((line) => {
    if (!lineMatchesId(line, lineId)) return line;
    const limit = maxServings ?? line.maxServings ?? null;
    return { ...line, quantity: clampQty(quantity, limit), maxServings: limit };
  });
}

export function removeLine(lines: CartLine[], lineId: string): CartLine[] {
  return lines.filter((line) => !lineMatchesId(line, lineId));
}

export interface StockAdjustment {
  menuItemId: string;
  available: number;
}

/** Recorta o quita las cantidades que no se pueden preparar con el stock actual. */
export function adjustLinesForStock(
  lines: CartLine[],
  adjustments: StockAdjustment[],
): CartLine[] {
  if (adjustments.length === 0) return lines;
  const remaining = new Map(
    adjustments.map((entry) => [entry.menuItemId, Math.max(0, Math.floor(entry.available))]),
  );
  let changed = false;
  const adjusted = lines.flatMap((line) => {
    if (!remaining.has(line.menuItemId)) return [line];
    const available = remaining.get(line.menuItemId) ?? 0;
    if (available >= line.quantity) {
      remaining.set(line.menuItemId, available - line.quantity);
      return [line];
    }
    changed = true;
    remaining.set(line.menuItemId, 0);
    return available > 0 ? [{ ...line, quantity: available }] : [];
  });
  return changed ? adjusted : lines;
}

export function cartCount(lines: CartLine[]): number {
  return lines.reduce((total, line) => total + line.quantity, 0);
}

export function cartTotals(lines: CartLine[], taxRate = TAX_RATE): CartTotals {
  const subtotal = lines.reduce(
    (total, line) => total + line.price * line.quantity,
    0,
  );
  const tax = Math.round(subtotal * taxRate);
  return {
    subtotal,
    tax,
    total: subtotal + tax,
    count: cartCount(lines),
  };
}

function isValidSelectedOption(value: unknown): value is SelectedOption {
  if (!value || typeof value !== "object") return false;
  const o = value as Record<string, unknown>;
  return (
    typeof o.groupId === "string" &&
    o.groupId.length > 0 &&
    typeof o.groupName === "string" &&
    typeof o.optionId === "string" &&
    o.optionId.length > 0 &&
    typeof o.optionName === "string" &&
    typeof o.priceDelta === "number" &&
    Number.isFinite(o.priceDelta)
  );
}

export function isValidCartLine(value: unknown): value is CartLine {
  if (!value || typeof value !== "object") return false;
  const line = value as Record<string, unknown>;
  const baseValid =
    typeof line.menuItemId === "string" &&
    line.menuItemId.length > 0 &&
    typeof line.name === "string" &&
    typeof line.price === "number" &&
    Number.isFinite(line.price) &&
    line.price >= 0 &&
    typeof line.quantity === "number" &&
    Number.isInteger(line.quantity) &&
    line.quantity > 0 &&
    line.quantity <= 99;
  if (!baseValid) return false;
  if (line.selectedOptions === undefined) return true;
  return (
    Array.isArray(line.selectedOptions) &&
    line.selectedOptions.every(isValidSelectedOption)
  );
}
