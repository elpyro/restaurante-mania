/**
 * Reconstruye `tenants/{tenantId}/customers` a partir del historial de `orders`.
 *
 * Uso:
 *   node firebase/scripts/backfill-customers.mjs latin-sushi
 *   node firebase/scripts/backfill-customers.mjs latin-sushi --dry-run
 *   node firebase/scripts/backfill-customers.mjs --all
 *
 * Es idempotente: agrupa pedidos por teléfono normalizado (> 5 dígitos),
 * conserva campos manuales existentes (tags, notes, visitas) y hace merge
 * solo de los campos calculados. Requiere firebase/service-account.json.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { webcrypto } from "node:crypto";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, "..", "..");
const serviceAccount = JSON.parse(
  fs.readFileSync(path.join(root, "firebase", "service-account.json"), "utf8"),
);
const PROJECT_ID = serviceAccount.project_id;
const BASE_URL = `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents`;

const args = process.argv.slice(2);
const dryRun = args.includes("--dry-run");
const allTenants = args.includes("--all");
const requestedTenants = args.filter((a) => !a.startsWith("--"));

if (!allTenants && requestedTenants.length === 0) {
  console.error(
    "Indica el tenant: node firebase/scripts/backfill-customers.mjs latin-sushi [--dry-run]",
  );
  process.exit(1);
}

let authToken = "";

function base64url(value) {
  return Buffer.from(value).toString("base64url");
}

function pemToDer(pem) {
  const body = pem
    .replace(/-----BEGIN [^-]+-----/g, "")
    .replace(/-----END [^-]+-----/g, "")
    .replace(/\s/g, "");
  return new Uint8Array(Buffer.from(body, "base64"));
}

async function getAccessToken() {
  if (authToken) return authToken;
  const now = Math.floor(Date.now() / 1000);
  const unsigned = [
    base64url(JSON.stringify({ alg: "RS256", typ: "JWT" })),
    base64url(
      JSON.stringify({
        iss: serviceAccount.client_email,
        scope:
          "https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/cloud-platform",
        aud: "https://oauth2.googleapis.com/token",
        iat: now,
        exp: now + 3600,
      }),
    ),
  ].join(".");
  const key = await webcrypto.subtle.importKey(
    "pkcs8",
    pemToDer(serviceAccount.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await webcrypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    Buffer.from(unsigned),
  );
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${base64url(new Uint8Array(signature))}`,
    }),
  });
  if (!response.ok) {
    throw new Error(`OAuth respondió ${response.status}: ${await response.text()}`);
  }
  authToken = (await response.json()).access_token;
  return authToken;
}

function encodeValue(value) {
  if (value === null || value === undefined) return { nullValue: null };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") {
    return Number.isInteger(value)
      ? { integerValue: String(value) }
      : { doubleValue: value };
  }
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(encodeValue) } };
  }
  if (typeof value === "object") {
    return { mapValue: { fields: encodeFields(value) } };
  }
  return { nullValue: null };
}

function encodeFields(data) {
  return Object.fromEntries(
    Object.entries(data).map(([key, value]) => [key, encodeValue(value)]),
  );
}

function decodeValue(value) {
  if (!value || typeof value !== "object") return value;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return value.doubleValue;
  if ("booleanValue" in value) return value.booleanValue;
  if ("nullValue" in value) return null;
  if ("timestampValue" in value) return value.timestampValue;
  if ("arrayValue" in value) {
    return (value.arrayValue.values ?? []).map(decodeValue);
  }
  if ("mapValue" in value) return decodeFields(value.mapValue.fields ?? {});
  return null;
}

function decodeFields(fields) {
  return Object.fromEntries(
    Object.entries(fields ?? {}).map(([key, value]) => [key, decodeValue(value)]),
  );
}

async function listCollection(collectionPath) {
  const token = await getAccessToken();
  const docs = [];
  let pageToken = "";
  do {
    const url = new URL(`${BASE_URL}/${collectionPath}`);
    url.searchParams.set("pageSize", "300");
    if (pageToken) url.searchParams.set("pageToken", pageToken);
    const response = await fetch(url, {
      headers: { Authorization: `Bearer ${token}` },
      cache: "no-store",
    });
    if (!response.ok) {
      throw new Error(
        `Firestore GET ${collectionPath} respondió ${response.status}: ${await response.text()}`,
      );
    }
    const payload = await response.json();
    for (const doc of payload.documents ?? []) {
      docs.push({
        id: doc.name.split("/").pop(),
        data: decodeFields(doc.fields),
      });
    }
    pageToken = payload.nextPageToken ?? "";
  } while (pageToken);
  return docs;
}

async function patchDoc(collectionPath, id, data) {
  if (dryRun) return;
  const token = await getAccessToken();
  const fields = encodeFields(data);
  const mask = Object.keys(fields)
    .map((field) => `updateMask.fieldPaths=${encodeURIComponent(field)}`)
    .join("&");
  const response = await fetch(
    `${BASE_URL}/${collectionPath}/${encodeURIComponent(id)}?${mask}`,
    {
      method: "PATCH",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ fields }),
      cache: "no-store",
    },
  );
  if (!response.ok) {
    throw new Error(
      `Firestore PATCH ${collectionPath}/${id} respondió ${response.status}: ${await response.text()}`,
    );
  }
}

function normalizePhone(value) {
  return String(value ?? "").replace(/\D/g, "");
}

function parseDate(value, fallbackMs = 0) {
  if (typeof value === "string") {
    const ms = Date.parse(value);
    if (Number.isFinite(ms)) return ms;
  }
  return fallbackMs;
}

function isoOr(value, fallback) {
  if (typeof value === "string" && value.trim()) return value;
  return fallback;
}

function normalizeOrderType(value) {
  return ["pickup", "delivery", "table"].includes(String(value))
    ? String(value)
    : "pickup";
}

function addAddresses(target, value) {
  const clean = String(value ?? "").trim();
  if (!clean) return;
  if (!target.some((a) => a.toLowerCase() === clean.toLowerCase())) {
    target.push(clean);
  }
}

async function backfillTenant(tenantId) {
  const basePath = `tenants/${encodeURIComponent(tenantId)}`;
  const [existingCustomers, orders] = await Promise.all([
    listCollection(`${basePath}/customers`),
    listCollection(`${basePath}/orders`),
  ]);

  const existingByPhone = new Map();
  for (const customer of existingCustomers) {
    const phone = normalizePhone(
      customer.data.normalizedPhone ?? customer.data.phone,
    );
    if (phone.length > 5) existingByPhone.set(phone, customer);
  }

  const groups = new Map();
  for (const order of orders) {
    const data = order.data;
    const normalized = normalizePhone(data.customerPhone);
    if (normalized.length <= 5) continue;
    const createdAt = isoOr(data.createdAt, new Date(0).toISOString());
    const status = String(data.status ?? "");
    const total = Number(data.total ?? 0) || 0;
    const entry = groups.get(normalized);
    if (!entry) {
      groups.set(normalized, {
        normalizedPhone: normalized,
        orders: 0,
        totalSpent: 0,
        firstCreatedAt: createdAt,
        lastCreatedAt: createdAt,
        latestName: String(data.customerName ?? "").trim(),
        latestPhone: String(data.customerPhone ?? "").trim(),
        latestAddress: String(data.deliveryAddress ?? "").trim(),
        latestType: normalizeOrderType(data.type),
        addresses: [],
      });
    }
    const current = groups.get(normalized);
    current.orders += 1;
    if (status !== "cancelled") current.totalSpent += total;
    addAddresses(current.addresses, data.deliveryAddress);

    if (parseDate(createdAt) < parseDate(current.firstCreatedAt)) {
      current.firstCreatedAt = createdAt;
    }
    if (parseDate(createdAt, 0) >= parseDate(current.lastCreatedAt, 0)) {
      current.lastCreatedAt = createdAt;
      const name = String(data.customerName ?? "").trim();
      if (name) current.latestName = name;
      const phone = String(data.customerPhone ?? "").trim();
      if (phone) current.latestPhone = phone;
      const address = String(data.deliveryAddress ?? "").trim();
      if (address) current.latestAddress = address;
      current.latestType = normalizeOrderType(data.type);
    }
  }

  const now = new Date().toISOString();
  let created = 0;
  let updated = 0;
  let unchanged = 0;

  for (const [normalized, group] of groups) {
    const existing = existingByPhone.get(normalized);
    const existingData = existing?.data ?? {};
    const id =
      existing?.id ?? `cus_${normalized}`.slice(0, 120);

    const existingAddresses = Array.isArray(existingData.addresses)
      ? existingData.addresses.filter((a) => typeof a === "string")
      : [];
    const addresses = [...existingAddresses];
    for (const address of group.addresses) addAddresses(addresses, address);

    const payload = {
      id,
      name:
        group.latestName ||
        String(existingData.name ?? "").trim() ||
        "",
      phone:
        group.latestPhone ||
        String(existingData.phone ?? "").trim() ||
        normalized,
      normalizedPhone: normalized,
      address:
        group.latestAddress ||
        String(existingData.address ?? "").trim() ||
        "",
      tags: Array.isArray(existingData.tags)
        ? existingData.tags.filter((t) => typeof t === "string")
        : [],
      notes: String(existingData.notes ?? ""),
      createdAt:
        parseDate(group.firstCreatedAt) < parseDate(existingData.createdAt, Infinity)
          ? group.firstCreatedAt
          : isoOr(existingData.createdAt, group.firstCreatedAt),
      updatedAt: now,
      lastOrderAt:
        parseDate(group.lastCreatedAt) >= parseDate(existingData.lastOrderAt, 0)
          ? group.lastCreatedAt
          : isoOr(existingData.lastOrderAt, group.lastCreatedAt),
      orderCount: group.orders,
      totalSpent: Number(group.totalSpent.toFixed(2)),
      lastType: group.latestType,
      addresses,
      visitCount: Number(existingData.visitCount ?? 0) || 0,
      visitHistory:
        existingData.visitHistory &&
        typeof existingData.visitHistory === "object" &&
        !Array.isArray(existingData.visitHistory)
          ? existingData.visitHistory
          : {},
    };

    if (existing) {
      const same = JSON.stringify({
        ...existingData,
        updatedAt: payload.updatedAt,
      }) === JSON.stringify(payload);
      updated += 1;
      console.log(
        `${dryRun ? "[dry-run] " : ""}actualizar ${tenantId}/customers/${id} (${normalized}) pedidos=${payload.orderCount} total=${payload.totalSpent}`,
      );
      if (same) unchanged += 1;
      await patchDoc(`${basePath}/customers`, id, payload);
    } else {
      created += 1;
      console.log(
        `${dryRun ? "[dry-run] " : ""}crear ${tenantId}/customers/${id} (${normalized}) ${payload.name || "(sin nombre)"} pedidos=${payload.orderCount}`,
      );
      await patchDoc(`${basePath}/customers`, id, payload);
    }
  }

  const untouched = existingCustomers.filter((customer) => {
    const phone = normalizePhone(
      customer.data.normalizedPhone ?? customer.data.phone,
    );
    return phone.length > 5 && !groups.has(phone);
  });

  console.log(
    `\nResumen ${tenantId}: orders=${orders.length} teléfonosÚnicos=${groups.size} existentes=${existingCustomers.length} creados=${created} actualizados=${updated} sinCambiosEfectivos=${unchanged} existentesSinPedidos=${untouched.length}\n`,
  );
}

async function listTenants() {
  const token = await getAccessToken();
  const tenants = [];
  let pageToken = "";
  do {
    const url = new URL(`${BASE_URL}/tenants`);
    url.searchParams.set("pageSize", "200");
    if (pageToken) url.searchParams.set("pageToken", pageToken);
    const response = await fetch(url, {
      headers: { Authorization: `Bearer ${token}` },
      cache: "no-store",
    });
    if (!response.ok) {
      throw new Error(`Firestore GET tenants respondió ${response.status}`);
    }
    const payload = await response.json();
    for (const doc of payload.documents ?? []) {
      tenants.push(doc.name.split("/").pop());
    }
    pageToken = payload.nextPageToken ?? "";
  } while (pageToken);
  return tenants;
}

async function main() {
  const tenants = allTenants ? await listTenants() : requestedTenants;
  for (const tenantId of tenants) {
    await backfillTenant(tenantId);
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
