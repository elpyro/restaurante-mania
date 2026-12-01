import { describe, expect, it, beforeEach, vi } from "vitest";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import {
  findHardcodedSecrets,
  hasInternalLeak,
  isOriginAllowed,
  isValidEmail,
  missingGitignorePatterns,
  missingSecurityHeaders,
  normalizeOrigin,
  resetAllowedOriginsCache,
  sanitizeText,
} from "../security";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const repoRoot = path.resolve(__dirname, "../../../../");

function readRepoFile(...parts: string[]): string {
  return fs.readFileSync(path.join(repoRoot, ...parts), "utf8");
}

function existsRepoFile(...parts: string[]): boolean {
  return fs.existsSync(path.join(repoRoot, ...parts));
}

describe("01 - Claves fuera del código", () => {
  it("no hay secretos hardcodeados en archivos fuente clave", () => {
    const files = [
      "web/src/lib/firebase/firebase.config.ts",
      "web/src/lib/firebase/admin.ts",
      "web/src/lib/firebase/rest.ts",
      "aministracion-software-mania/src/lib/firebase/admin.ts",
      "aministracion-software-mania/src/lib/firebase/client.ts",
    ];
    for (const rel of files) {
      if (!existsRepoFile(rel)) continue;
      const content = readRepoFile(rel);
      expect(findHardcodedSecrets(content), `secret in ${rel}`).toEqual([]);
    }
  });

  it(".env.example existe y no contiene valores reales de secretos", () => {
    const content = readRepoFile(".env.example");
    expect(content).toContain("NEXT_PUBLIC_FIREBASE_API_KEY=");
    expect(content).not.toMatch(/AIza[0-9A-Za-z_-]{35}/);
    expect(content).not.toContain("-----BEGIN");
  });
});

describe("02 - Contraseñas con hash", () => {
  it("no hay almacenamiento de contraseña en texto plano en código fuente", () => {
    const suspicious: string[] = [];
    const scanDirs = ["web/src", "aministracion-software-mania/src", "firebase/functions/src"];
    const re = /(password|passwd)\s*[:=]\s*["'][^"']{4,}["']/i;
    for (const dir of scanDirs) {
      const abs = path.join(repoRoot, dir);
      if (!fs.existsSync(abs)) continue;
      const stack = [abs];
      while (stack.length) {
        const cur = stack.pop()!;
        for (const entry of fs.readdirSync(cur, { withFileTypes: true })) {
          const p = path.join(cur, entry.name);
          if (entry.isDirectory()) {
            if (["node_modules", ".next", ".git"].includes(entry.name)) continue;
            stack.push(p);
          } else if (/\.(ts|tsx|js|mjs)$/.test(entry.name)) {
            const c = fs.readFileSync(p, "utf8");
            if (re.test(c) && !p.includes("__tests__")) suspicious.push(path.relative(repoRoot, p));
          }
        }
      }
    }
    expect(suspicious).toEqual([]);
  });
});

describe("03 - Límite de intentos en el login / endpoints sensibles", () => {
  it("helper de rate-limit limita después del máximo", async () => {
    const { checkRateLimit } = await import("../rate-limit");
    const key = `sec-test-${Date.now()}-${Math.random()}`;
    const opts = { key, limit: 2, windowMs: 60_000 };
    expect((await checkRateLimit(opts)).ok).toBe(true);
    expect((await checkRateLimit(opts)).ok).toBe(true);
    expect((await checkRateLimit(opts)).ok).toBe(false);
  });
});

describe("04 - Login en cada ruta protegida", () => {
  it("rutas admin de aministracion-software-mania exigen requireInternalAdmin", () => {
    const adminDir = path.join(repoRoot, "aministracion-software-mania/src/app/api/admin");
    const routes: string[] = [];
    const stack = [adminDir];
    while (stack.length) {
      const cur = stack.pop()!;
      for (const e of fs.readdirSync(cur, { withFileTypes: true })) {
        const p = path.join(cur, e.name);
        if (e.isDirectory()) stack.push(p);
        else if (e.name === "route.ts") routes.push(p);
      }
    }
    expect(routes.length).toBeGreaterThan(0);
    for (const r of routes) {
      const c = fs.readFileSync(r, "utf8");
      expect(c, path.relative(repoRoot, r)).toContain("requireInternalAdmin");
    }
  });
});

describe("05 - Cada usuario, solo sus datos", () => {
  it("firestore.rules contiene helpers de tenant y aislamiento", () => {
    const rules = readRepoFile("firebase/firestore.rules");
    expect(rules).toContain("isSignedIn()");
    expect(rules).toContain("tenantRole(tenantId)");
    expect(rules).toContain("isTenantStaff(tenantId)");
    expect(rules).toMatch(/allow read, write: if false/);
  });
});

describe("06 - Validar todo lo que llega", () => {
  it("sanitizeText elimina control chars y limita longitud", () => {
    expect(sanitizeText("  hola\u0000mundo  ", 8)).toBe("holamund");
    expect(sanitizeText(123, 10)).toBe("");
  });

  it("isValidEmail valida formato básico", () => {
    expect(isValidEmail("a@b.co")).toBe(true);
    expect(isValidEmail("malo")).toBe(false);
    expect(isValidEmail("sin@dominio")).toBe(false);
  });
});

describe("07 - Nada sin escapar (XSS)", () => {
  it("JsonLd escapa < para prevenir script injection", () => {
    const c = readRepoFile("web/src/components/JsonLd.tsx");
    expect(c).toContain("replace(/</g");
  });

  it("no se usa dangerouslySetInnerHTML con entrada cruda de usuario en helpers", () => {
    // Búsqueda estática simple: no debe haber dangerouslySetInnerHTML fuera de archivos conocidos seguros.
    const allowed = new Set([
      "web/src/components/JsonLd.tsx",
      "web/src/app/layout.tsx",
    ]);
    const hits: string[] = [];
    const scanDirs = ["web/src", "aministracion-software-mania/src"];
    for (const dir of scanDirs) {
      const abs = path.join(repoRoot, dir);
      if (!fs.existsSync(abs)) continue;
      const stack = [abs];
      while (stack.length) {
        const cur = stack.pop()!;
        for (const e of fs.readdirSync(cur, { withFileTypes: true })) {
          const p = path.join(cur, e.name);
          if (e.isDirectory()) stack.push(p);
          else if (/\.(ts|tsx)$/.test(e.name) && !e.name.includes(".test.") && !p.includes("__tests__")) {
            const c = fs.readFileSync(p, "utf8");
            const rel = path.relative(repoRoot, p).replace(/\\/g, "/");
            if (c.includes("dangerouslySetInnerHTML") && !allowed.has(rel)) hits.push(rel);
          }
        }
      }
    }
    expect(hits).toEqual([]);
  });
});

describe("08 - CORS solo a tu dominio", () => {
  beforeEach(() => {
    resetAllowedOriginsCache();
    vi.unstubAllEnvs();
  });

  it("rechaza origenes no permitidos", () => {
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://mi-restaurante.com");
    resetAllowedOriginsCache();
    const req = new Request("https://mi-restaurante.com/api/orders", {
      method: "POST",
      headers: { origin: "https://evil.com" },
    });
    expect(isOriginAllowed(req)).toBe(false);
  });

  it("permite origen propio", () => {
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://mi-restaurante.com");
    resetAllowedOriginsCache();
    const req = new Request("https://mi-restaurante.com/api/orders", {
      method: "POST",
      headers: { origin: "https://mi-restaurante.com" },
    });
    expect(isOriginAllowed(req)).toBe(true);
  });

  it("permite requests sin Origin (server-to-server)", () => {
    const req = new Request("https://mi-restaurante.com/api/orders", { method: "POST" });
    expect(isOriginAllowed(req)).toBe(true);
  });
});

describe("09 - Cabeceras de seguridad", () => {
  it("next.config de web define headers de seguridad", () => {
    const c = readRepoFile("web/next.config.mjs");
    expect(c).toContain("X-Content-Type-Options");
    expect(c).toContain("X-Frame-Options");
    expect(c).toContain("Strict-Transport-Security");
    expect(c).toContain("Content-Security-Policy");
  });

  it("next.config de administracion define headers de seguridad", () => {
    const c = readRepoFile("aministracion-software-mania/next.config.mjs");
    expect(c).toContain("X-Content-Type-Options");
    expect(c).toContain("X-Frame-Options");
    expect(c).toContain("Strict-Transport-Security");
  });

  it("detecta headers faltantes", () => {
    expect(missingSecurityHeaders({ "x-content-type-options": "nosniff" })).toEqual([
      "x-frame-options",
      "referrer-policy",
      "strict-transport-security",
    ]);
  });
});

describe("10 - Sesiones: cookie segura", () => {
  it("no se crean cookies inseguras manualmente en source", () => {
    const hits: string[] = [];
    const scanDirs = ["web/src", "aministracion-software-mania/src"];
    for (const dir of scanDirs) {
      const abs = path.join(repoRoot, dir);
      if (!fs.existsSync(abs)) continue;
      const stack = [abs];
      while (stack.length) {
        const cur = stack.pop()!;
        for (const e of fs.readdirSync(cur, { withFileTypes: true })) {
          const p = path.join(cur, e.name);
          if (e.isDirectory()) stack.push(p);
          else if (/\.(ts|tsx)$/.test(e.name)) {
            const c = fs.readFileSync(p, "utf8");
            if (/document\.cookie\s*=/.test(c)) hits.push(path.relative(repoRoot, p));
            if (/cookies\(\)\.set\(/.test(c) && !/httpOnly\s*:\s*true/.test(c)) {
              hits.push(path.relative(repoRoot, p));
            }
          }
        }
      }
    }
    expect(hits).toEqual([]);
  });
});

describe("11 - Errores sin detalles internos", () => {
  it("hasInternalLeak detecta fugas comunes", () => {
    expect(hasInternalLeak("Error: DB at Object.<anonymous> (/app/x.ts:1:1)")).toBe(true);
    expect(hasInternalLeak("FIREBASE_SERVICE_ACCOUNT_JSON missing")).toBe(true);
    expect(hasInternalLeak("No se pudo crear el pedido.")).toBe(false);
  });

  it("rutas API de web no exponen error.message directamente al cliente", () => {
    const apiDir = path.join(repoRoot, "web/src/app/api");
    const offenders: string[] = [];
    const stack = [apiDir];
    while (stack.length) {
      const cur = stack.pop()!;
      for (const e of fs.readdirSync(cur, { withFileTypes: true })) {
        const p = path.join(cur, e.name);
        if (e.isDirectory()) stack.push(p);
        else if (e.name === "route.ts") {
          const c = fs.readFileSync(p, "utf8");
          // Patrón riesgoso: devolver error.message/stack al JSON de respuesta.
          if (/NextResponse\.json\([\s\S]{0,200}error\.message|error\.stack/.test(c)) {
            offenders.push(path.relative(repoRoot, p));
          }
        }
      }
    }
    expect(offenders).toEqual([]);
  });
});

describe("12 - .gitignore y .env", () => {
  it(".gitignore raiz incluye patrones criticos", () => {
    const c = readRepoFile(".gitignore");
    expect(missingGitignorePatterns(c)).toEqual([]);
  });

  it(".env.example existe en raiz", () => {
    expect(existsRepoFile(".env.example")).toBe(true);
  });

  it("no hay archivos .env reales trackeados", () => {
    // Verificación estática por existencia en gitignore: los .env están ignorados.
    const root = readRepoFile(".gitignore");
    expect(root).toMatch(/^\.env$/m);
    expect(root).toContain(".env.local");
  });
});
