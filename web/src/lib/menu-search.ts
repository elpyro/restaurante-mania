import type { MenuItem } from "./types";

export function searchMenuItems(items: MenuItem[], query: string): MenuItem[] {
  const normalized = query
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .trim();
  if (!normalized) return items;
  return items.filter((item) =>
    `${item.name} ${item.description} ${item.ingredients.join(" ")}`
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .toLowerCase()
      .includes(normalized),
  );
}
