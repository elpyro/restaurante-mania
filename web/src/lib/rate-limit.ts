import { NextResponse } from "next/server";
import type { Transaction } from "firebase-admin/firestore";

import { AdminUnavailableError, getAdminFirestore } from "@/lib/firebase/admin";

type LimitResult =
  | { ok: true; remaining: number; retryAfterMs: 0 }
  | { ok: false; remaining: 0; retryAfterMs: number };

type Bucket = { count: number; resetAt: number };
type RateLimitOptions = {
  key: string;
  limit: number;
  windowMs: number;
};

const memoryBuckets = new Map<string, Bucket>();
const NO_STORE = { "Cache-Control": "no-store" } as const;

function now(): number {
  return Date.now();
}

function cleanupMemory(): void {
  if (memoryBuckets.size < 5000) return;
  const t = now();
  for (const [key, bucket] of memoryBuckets) {
    if (bucket.resetAt <= t) memoryBuckets.delete(key);
  }
}

function checkMemory({ key, limit, windowMs }: RateLimitOptions): LimitResult {
  cleanupMemory();
  const t = now();
  const current = memoryBuckets.get(key);
  if (!current || current.resetAt <= t) {
    memoryBuckets.set(key, { count: 1, resetAt: t + windowMs });
    return { ok: true, remaining: Math.max(0, limit - 1), retryAfterMs: 0 };
  }
  if (current.count >= limit) {
    return {
      ok: false,
      remaining: 0,
      retryAfterMs: Math.max(1, current.resetAt - t),
    };
  }
  current.count += 1;
  return {
    ok: true,
    remaining: Math.max(0, limit - current.count),
    retryAfterMs: 0,
  };
}

async function checkFirestore({
  key,
  limit,
  windowMs,
}: RateLimitOptions): Promise<LimitResult> {
  const db = await getAdminFirestore();
  const ref = db.collection("_rateLimits").doc(key);
  const t = now();
  return db.runTransaction(async (tx: Transaction) => {
    const snap = await tx.get(ref);
    const data = snap.exists ? (snap.data() as Partial<Bucket>) : undefined;
    const resetAt =
      typeof data?.resetAt === "number" && data.resetAt > t
        ? data.resetAt
        : t + windowMs;
    const count =
      typeof data?.count === "number" && data.resetAt === resetAt
        ? data.count
        : typeof data?.count === "number" && (data.resetAt ?? 0) > t
          ? data.count
          : 0;

    if (count >= limit) {
      return {
        ok: false as const,
        remaining: 0,
        retryAfterMs: Math.max(1, resetAt - t),
      };
    }

    const nextCount = count + 1;
    tx.set(
      ref,
      {
        count: nextCount,
        resetAt,
        updatedAt: new Date(t).toISOString(),
        expiresAt: new Date(resetAt + windowMs).toISOString(),
      },
      { merge: true },
    );
    return {
      ok: true as const,
      remaining: Math.max(0, limit - nextCount),
      retryAfterMs: 0,
    };
  });
}

export async function checkRateLimit(
  options: RateLimitOptions,
): Promise<LimitResult> {
  if (options.limit <= 0) return { ok: false, remaining: 0, retryAfterMs: options.windowMs };
  try {
    return await checkFirestore(options);
  } catch (error) {
    if (!(error instanceof AdminUnavailableError)) {
      console.warn("[rate-limit] Firestore unavailable, using memory:", error);
    }
    return checkMemory(options);
  }
}

export function getClientIp(request: Request): string {
  const h = request.headers;
  const candidates = [
    h.get("x-nf-client-connection-ip"),
    h.get("x-real-ip"),
    h.get("x-forwarded-for")?.split(",")[0]?.trim(),
  ];
  for (const value of candidates) {
    if (value) return value.slice(0, 120);
  }
  return "unknown";
}

export function rateLimitResponse(
  result: Extract<LimitResult, { ok: false }>,
  message = "Demasiados intentos. Espera un momento e intenta de nuevo.",
): NextResponse {
  const retryAfterSeconds = Math.max(1, Math.ceil(result.retryAfterMs / 1000));
  return NextResponse.json(
    {
      error: message,
      retryAfterSeconds,
    },
    {
      status: 429,
      headers: {
        ...NO_STORE,
        "Retry-After": String(retryAfterSeconds),
      },
    },
  );
}

export function rateLimitKey(
  route: string,
  tenantId: string,
  request: Request,
): string {
  const ip = getClientIp(request).replace(/[^a-zA-Z0-9:._-]/g, "_");
  const safeTenant = tenantId.replace(/[^a-z0-9_-]/gi, "_").slice(0, 64);
  const safeRoute = route.replace(/[^a-z0-9_-]/gi, "_").slice(0, 64);
  return `${safeRoute}__${safeTenant}__${ip}`.slice(0, 500);
}
