export type MenuItemStatus = "available" | "unavailable" | "limited";

export interface Category {
  id: string;
  name: string;
  slug: string;
  description: string;
  order: number;
  emoji: string;
}

export interface RecipeIngredient {
  ingredientId: string;
  quantity: number;
}

export interface MenuOption {
  id: string;
  name: string;
  /** Ajuste de precio sobre el precio base del plato (puede ser 0). */
  priceDelta?: number;
  available?: boolean;
}

export interface MenuOptionGroup {
  id: string;
  name: string;
  required?: boolean;
  minSelect?: number;
  maxSelect?: number;
  options: MenuOption[];
}

export interface SelectedOption {
  groupId: string;
  groupName: string;
  optionId: string;
  optionName: string;
  priceDelta: number;
}

export interface MenuItem {
  id: string;
  name: string;
  slug: string;
  description: string;
  price: number;
  categoryId: string;
  categorySlug: string;
  status: MenuItemStatus;
  ingredients: string[];
  allergens: string[];
  emoji: string;
  featured: boolean;
  prepMinutes: number;
  calories: number;
  sku?: string;
  imageUrl?: string;
  videoUrl?: string;
  recipe?: RecipeIngredient[];
  /** Max porciones preparables según stock de ingredientes; null = sin límite conocido. */
  maxServings?: number | null;
  manualStatus?: "unavailable" | null;
  statusReason?: "manual" | "ingredients" | null;
  /** Variantes/subopciones (p. ej. sabor). El cliente debe elegir antes de agregar. */
  optionGroups?: MenuOptionGroup[];
}

export type OrderType = "pickup" | "delivery" | "table";
export type OrderStatus =
  | "pending"
  | "confirmed"
  | "preparing"
  | "ready"
  | "sent"
  | "delivered"
  | "cancelled";
export type PaymentStatus = "pending" | "paid" | "refunded";
export type PaymentMethod = "cash" | "card" | "nequi" | "daviplata";

export interface OrderItem {
  menuItemId: string;
  name: string;
  price: number;
  quantity: number;
  emoji: string;
  imageUrl?: string;
  /** Variante elegida por el cliente (p. ej. sabor). */
  selectedOptions?: SelectedOption[];
}

export interface Order {
  id: string;
  code: string;
  customerName: string;
  customerPhone: string;
  deliveryAddress?: string;
  type: OrderType;
  tableNumber: number | null;
  items: OrderItem[];
  subtotal: number;
  tax: number;
  total: number;
  status: OrderStatus;
  paymentStatus: PaymentStatus;
  paymentMethod: PaymentMethod;
  notes: string;
  createdAt: string;
  updatedAt: string;
  source: "web" | "app";
  /** Evita descontar dos veces el mismo pedido al sincronizar con la app. */
  inventoryDeducted?: boolean;
  /** Momento y autor del cobro; no cambia con actualizaciones posteriores. */
  paidAt?: string;
  paidBy?: string;
  paidByName?: string;
}

export interface CashShift {
  id: string;
  label: string;
  openedAt: string;
  openedBy?: string;
  openedByName: string;
  closedAt?: string | null;
  closedBy?: string;
  closedByName?: string;
  orderCount: number;
  total: number;
  /** Ventas sin domicilio ni propina. */
  salesTotal?: number;
  deliveryTotal?: number;
  tipTotal?: number;
  totalsByPaymentMethod: Partial<Record<PaymentMethod, number>>;
  closingAmount?: number | null;
  notes: string;
  status: "open" | "closed";
}

export interface CartLine {
  menuItemId: string;
  name: string;
  price: number;
  quantity: number;
  emoji: string;
  imageUrl?: string;
  /** Límite por ingredientes; null/undefined = sin límite conocido. */
  maxServings?: number | null;
  /** Variante elegida por el cliente (p. ej. sabor). */
  selectedOptions?: SelectedOption[];
}

export interface CartTotals {
  subtotal: number;
  tax: number;
  total: number;
  count: number;
}

export const ORDER_STATUS_LABELS: Record<OrderStatus, string> = {
  pending: "Pendiente",
  confirmed: "Confirmado",
  preparing: "En preparación",
  ready: "Listo",
  sent: "Enviado",
  delivered: "Enviado",
  cancelled: "Cancelado",
};

export const ORDER_TYPE_LABELS: Record<OrderType, string> = {
  pickup: "Para recoger",
  delivery: "Domicilio",
  table: "En mesa",
};

export const PAYMENT_METHOD_LABELS: Record<PaymentMethod, string> = {
  cash: "Efectivo",
  card: "Tarjeta",
  nequi: "Nequi",
  daviplata: "Daviplata",
};
