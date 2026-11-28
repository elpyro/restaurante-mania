import { describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  getOrderById: vi.fn(),
  updateOrder: vi.fn(),
  syncMenuStatusesFromStock: vi.fn(),
  requireApiRole: vi.fn(),
}));

vi.mock("@/lib/orders", () => ({
  getOrderById: mocks.getOrderById,
  updateOrder: mocks.updateOrder,
  OrderValidationError: class OrderValidationError extends Error {},
}));

vi.mock("@/lib/menu", () => ({
  syncMenuStatusesFromStock: mocks.syncMenuStatusesFromStock,
}));

vi.mock("@/lib/api-auth", () => ({
  ORDER_READ_ROLES: new Set(["admin", "cashier", "waiter", "cook"]),
  ORDER_WRITE_ROLES: new Set(["admin", "cashier", "waiter"]),
  requireApiRole: mocks.requireApiRole,
}));

import { PATCH } from "../route";

describe("PATCH /api/orders/[id]", () => {
  it("acepta inventoryDeducted como único cambio", async () => {
    mocks.updateOrder.mockReset();
    mocks.syncMenuStatusesFromStock.mockReset();
    mocks.requireApiRole.mockReset();
    mocks.requireApiRole.mockResolvedValue({
      identity: { uid: "u1", role: "admin", roleSource: "firestore" },
    });
    mocks.updateOrder.mockResolvedValue({
      id: "order-1",
      inventoryDeducted: true,
    });
    mocks.syncMenuStatusesFromStock.mockResolvedValue([]);

    const response = await PATCH(
      new Request("http://localhost/api/orders/order-1", {
        method: "PATCH",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ inventoryDeducted: true }),
      }),
      { params: Promise.resolve({ id: "order-1" }) },
    );

    expect(response.status).toBe(200);
    expect(mocks.updateOrder).toHaveBeenCalledWith(
      "order-1",
      { inventoryDeducted: true },
      "mania",
    );
  });

  it("rechaza una petición sin cambios", async () => {
    mocks.requireApiRole.mockReset();
    mocks.requireApiRole.mockResolvedValue({
      identity: { uid: "u1", role: "admin", roleSource: "firestore" },
    });
    const response = await PATCH(
      new Request("http://localhost/api/orders/order-1", {
        method: "PATCH",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({}),
      }),
      { params: Promise.resolve({ id: "order-1" }) },
    );

    expect(response.status).toBe(400);
  });
});
