import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";

const MUTATING = new Set(["POST", "PUT", "PATCH", "DELETE"]);

function normalizeOrigin(value: string | null | undefined): string | null {
  if (!value) return null;
  try {
    const url = new URL(value);
    if (url.protocol !== "http:" && url.protocol !== "https:") return null;
    return url.origin.toLowerCase();
  } catch {
    return null;
  }
}

function isOriginAllowed(request: NextRequest): boolean {
  const origin = normalizeOrigin(request.headers.get("origin"));
  if (!origin) return true;

  const host = request.headers.get("x-forwarded-host") ?? request.headers.get("host");
  if (host) {
    const proto = request.headers.get("x-forwarded-proto") ?? "https";
    const self = normalizeOrigin(`${proto}://${host}`);
    if (self && origin === self) return true;
    const httpSelf = normalizeOrigin(`http://${host}`);
    if (httpSelf && origin === httpSelf) return true;
  }

  try {
    if (origin === new URL(request.url).origin.toLowerCase()) return true;
  } catch {
    // ignore
  }

  const configured = (process.env.ALLOWED_ORIGINS ?? "")
    .split(",")
    .map((v) => normalizeOrigin(v.trim()))
    .filter((v): v is string => !!v);
  return configured.includes(origin);
}

export function middleware(request: NextRequest) {
  const { pathname } = request.nextUrl;

  if (pathname.startsWith("/api/") && MUTATING.has(request.method)) {
    if (!isOriginAllowed(request)) {
      return NextResponse.json(
        { error: "Origen no permitido." },
        { status: 403, headers: { "Cache-Control": "no-store" } },
      );
    }
  }

  if (pathname.startsWith("/api/") && request.method === "OPTIONS") {
    if (!isOriginAllowed(request)) {
      return NextResponse.json(
        { error: "Origen no permitido." },
        { status: 403, headers: { "Cache-Control": "no-store" } },
      );
    }
    const origin = request.headers.get("origin") ?? "";
    return new NextResponse(null, {
      status: 204,
      headers: {
        "Access-Control-Allow-Origin": origin || "*",
        "Access-Control-Allow-Methods": "GET,POST,PUT,PATCH,DELETE,OPTIONS",
        "Access-Control-Allow-Headers": "Content-Type, Authorization",
        "Access-Control-Max-Age": "86400",
        Vary: "Origin",
      },
    });
  }

  const response = NextResponse.next();
  if (pathname.startsWith("/api/")) {
    const origin = request.headers.get("origin");
    if (origin && isOriginAllowed(request)) {
      response.headers.set("Access-Control-Allow-Origin", origin);
      response.headers.set("Vary", "Origin");
    }
  }
  return response;
}

export const config = {
  matcher: ["/api/:path*"],
};
