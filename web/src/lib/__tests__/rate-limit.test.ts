import { describe, expect, it, vi } from "vitest";

vi.mock("@/lib/firebase/admin", () => ({
  AdminUnavailableError: class AdminUnavailableError extends Error {},
  getAdminFirestore: vi.fn(async () => {
    throw new Error("no admin");
  }),
}));

import { checkRateLimit, getClientIp, rateLimitKey } from "../rate-limit";

describe("rate-limit", () => {
  it("permite hasta el límite y luego bloquea", async () => {
    const key = `test-${Date.now()}-${Math.random()}`;
    const opts = { key, limit: 2, windowMs: 60_000 };
    expect((await checkRateLimit(opts)).ok).toBe(true);
    expect((await checkRateLimit(opts)).ok).toBe(true);
    const third = await checkRateLimit(opts);
    expect(third.ok).toBe(false);
    if (!third.ok) expect(third.retryAfterMs).toBeGreaterThan(0);
  });

  it("extrae IP de headers comunes", () => {
    const req = new Request("http://localhost", {
      headers: { "x-forwarded-for": "1.2.3.4, 5.6.7.8" },
    });
    expect(getClientIp(req)).toBe("1.2.3.4");
  });

  it("genera clave estable por ruta, tenant e IP", () => {
    const req = new Request("http://localhost", {
      headers: { "x-real-ip": "9.9.9.9" },
    });
    expect(rateLimitKey("orders-create", "mania", req)).toBe(
      "orders-create__mania__9.9.9.9",
    );
  });
});
