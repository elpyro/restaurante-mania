import { NextResponse } from "next/server";

export const NO_STORE_HEADERS = { "Cache-Control": "no-store" } as const;

export const SECURITY_HEADERS: Record<string, string> = {
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
  "Referrer-Policy": "strict-origin-when-cross-origin",
  "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
  "X-DNS-Prefetch-Control": "on",
  "Strict-Transport-Security": "max-age=63072000; includeSubDomains; preload",
};

/** Normaliza un origen para comparación (scheme + host + port, sin path). */
export function normalizeOrigin(value: string | null | undefined): string | null {
  if (!value) return null;
  try {
    const url = new URL(value);
    if (url.protocol !== "http:" && url.protocol !== "https:") return null;
    return url.origin.toLowerCase();
  } catch {
    return null;
  }
}

function parseAllowedOrigins(): Set<string> {
  const raw = [
    process.env.NEXT_PUBLIC_SITE_URL,
    process.env.SITE_URL,
    process.env.ALLOWED_ORIGINS,
  ]
    .filter((v): v is string => typeof v === "string" && v.trim().length > 0)
    .flatMap((v) => v.split(","))
    .map((v) => normalizeOrigin(v.trim()))
    .filter((v): v is string => !!v);

  // Desarrollo local común.
  raw.push("http://localhost:3000", "http://127.0.0.1:3000");
  return new Set(raw);
}

let allowedOriginsCache: Set<string> | null = null;
export function getAllowedOrigins(): Set<string> {
  if (!allowedOriginsCache) allowedOriginsCache = parseAllowedOrigins();
  return allowedOriginsCache;
}

/** Para tests: limpia cache de orígenes permitidos. */
export function resetAllowedOriginsCache(): void {
  allowedOriginsCache = null;
}

/**
 * Valida el Origin de requests mutantes. Permite:
 * - requests sin Origin (server-to-server, curl, same-origin en algunos casos)
 *   solo si no son cross-site navegables; para mutaciones con Origin presente, se exige allowlist.
 * - Origin en allowlist o igual al host de la request.
 */
export function isOriginAllowed(request: Request): boolean {
  const origin = normalizeOrigin(request.headers.get("origin"));
  if (!origin) return true; // sin Origin: no es CORS navegable típico

  const allowed = getAllowedOrigins();
  if (allowed.has(origin)) return true;

  const host = request.headers.get("x-forwarded-host") ?? request.headers.get("host");
  if (host) {
    const proto = request.headers.get("x-forwarded-proto") ?? "https";
    const self = normalizeOrigin(`${proto}://${host}`);
    if (self && origin === self) return true;
    const httpSelf = normalizeOrigin(`http://${host}`);
    if (httpSelf && origin === httpSelf) return true;
  }

  try {
    const reqOrigin = new URL(request.url).origin.toLowerCase();
    if (origin === reqOrigin) return true;
  } catch {
    // ignore
  }

  return false;
}

export function forbiddenOriginResponse(): NextResponse {
  return NextResponse.json(
    { error: "Origen no permitido." },
    { status: 403, headers: NO_STORE_HEADERS },
  );
}

/** Respuesta de error segura: no expone detalles internos. */
export function safeErrorResponse(
  status: number,
  publicMessage: string,
  internalError?: unknown,
): NextResponse {
  if (internalError) {
    const detail =
      internalError instanceof Error ? internalError.message : String(internalError);
    // Log interno, nunca al cliente.
    console.error("[api] internal error:", detail);
  }
  return NextResponse.json(
    { error: publicMessage },
    { status, headers: NO_STORE_HEADERS },
  );
}

/** Limpia texto libre de control chars y limita longitud. */
export function sanitizeText(value: unknown, maxLen: number): string {
  if (typeof value !== "string") return "";
  // Remueve caracteres de control excepto \n \t \r
  const cleaned = value.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "");
  return cleaned.trim().slice(0, maxLen);
}

/** Valida que un string tenga forma de email básica. */
export function isValidEmail(value: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value) && value.length <= 254;
}

/** Detecta patrones obvios de secret hardcodeado en código fuente. */
export function findHardcodedSecrets(content: string): string[] {
  const findings: string[] = [];
  const patterns: Array<{ name: string; re: RegExp }> = [
    { name: "Firebase private key", re: /-----BEGIN (?:RSA |EC |)?PRIVATE KEY-----/ },
    { name: "AWS key", re: /AKIA[0-9A-Z]{16}/ },
    { name: "Google API key literal", re: /AIza[0-9A-Za-z_-]{35}/ },
    { name: "Hardcoded password assignment", re: /(?:password|passwd|pwd)\s*[:=]\s*["'][^"']{8,}["']/i },
    { name: "Bearer token literal", re: /Bearer\s+[A-Za-z0-9\-._~+/]+=*/ },
  ];
  for (const { name, re } of patterns) {
    if (re.test(content)) findings.push(name);
  }
  return findings;
}

/** Valida que headers de seguridad requeridos estén presentes. */
export function missingSecurityHeaders(
  headers: Record<string, string | undefined>,
): string[] {
  const required = [
    "x-content-type-options",
    "x-frame-options",
    "referrer-policy",
    "strict-transport-security",
  ];
  return required.filter((h) => !headers[h]);
}

/** Verifica que .gitignore contenga patrones críticos. */
export function missingGitignorePatterns(content: string): string[] {
  const required = [".env", ".env.local", "*.pem", "*.key", "node_modules"];
  return required.filter((p) => !content.includes(p));
}

/** Verifica que una respuesta de error no filtre detalles internos. */
export function hasInternalLeak(text: string): boolean {
  const leaks = [
    /at\s+\S+\s+\(/, // stack trace
    /node_modules[\\/]/i,
    /FIREBASE_SERVICE_ACCOUNT/i,
    /private_key/i,
    /Error:\s+\w+Error:/, // nested error
    /ECONNREFUSED|ENOTFOUND|EACCES/,
    /\/home\/|C:\\Users\\/i, // absolute paths
  ];
  return leaks.some((re) => re.test(text));
}
