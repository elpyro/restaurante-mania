// Reparación de perfiles con UID local (u-…) a documentos con UID real.
// Solo escribe con --apply; por defecto muestra el dry-run.
//
//   node scripts/repair-tenant-users.mjs           # dry-run
//   node scripts/repair-tenant-users.mjs --apply   # aplicar
//
// Funciona para cualquier tenant: recorre tenants/*/users, resuelve el UID real
// por correo con Admin SDK y deja que syncAllUserOnUserWrite reconstruya all_user.
import { randomBytes } from 'node:crypto';

import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';

const APPLY = process.argv.includes('--apply');
const PROJECT = 'restaurante-mania-e47a0';
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const now = () => new Date().toISOString();
const normEmail = (value) =>
  typeof value === 'string' && EMAIL_RE.test(value.trim().toLowerCase())
    ? value.trim().toLowerCase()
    : null;
const isLocalUid = (value) =>
  typeof value === 'string' && value.startsWith('u-');

initializeApp({ projectId: PROJECT });
const db = getFirestore();
const auth = getAuth();

const tenantRefs = await db.collection('tenants').listDocuments();
const grouped = new Map();
const unresolved = [];

for (const tenantRef of tenantRefs) {
  const tenantId = tenantRef.id;
  const snapshot = await tenantRef.collection('users').get();
  for (const doc of snapshot.docs) {
    const data = doc.data() ?? {};
    const email = normEmail(data.email);
    const statedUid = typeof data.uid === 'string' ? data.uid.trim() : '';
    const sourceUid = isLocalUid(statedUid) ? '' : statedUid;
    let realUid = sourceUid;

    if (!realUid && email) {
      try {
        realUid = (await auth.getUserByEmail(email)).uid;
      } catch (error) {
        if (error?.code !== 'auth/user-not-found') throw error;
      }
    }

    if (!realUid) {
      unresolved.push({ tenantId, docId: doc.id, email, reason: 'sin UID real' });
      continue;
    }

    const needsMove = doc.id !== realUid;
    const needsPatch =
      needsMove ||
      data.uid !== realUid ||
      isLocalUid(data.id) ||
      typeof data.createdAt !== 'string' ||
      data.status !== 'active';
    if (!needsPatch && !email) continue;
    if (!needsPatch) continue;

    const key = `${tenantId}|${realUid}`;
    if (!grouped.has(key)) {
      grouped.set(key, {
        tenantId,
        email,
        realUid,
        sources: [],
        createAccount: false,
      });
    }
    const entry = grouped.get(key);
    entry.sources.push({ ref: doc.ref, id: doc.id, data });
    if (email && !entry.email) entry.email = email;
  }
}

// Si no hay cuenta de Auth para un correo, se crea por invitación.
for (const entry of grouped.values()) {
  if (!entry.email) continue;
  try {
    await auth.getUser(entry.realUid);
  } catch (error) {
    if (error?.code !== 'auth/user-not-found') throw error;
    entry.createAccount = true;
  }
}

const plans = [...grouped.values()].sort(
  (a, b) => a.tenantId.localeCompare(b.tenantId) || a.email.localeCompare(b.email),
);

console.log(` tenants: ${tenantRefs.length}`);
console.log(` planes de reparación: ${plans.length}`);
console.log(` sin resolver: ${unresolved.length}`);
for (const item of unresolved) {
  console.log(
    `  ? ${item.tenantId}/${item.docId} (${item.email ?? 'sin correo'}): ${item.reason}`,
  );
}

for (const plan of plans) {
  const moves = plan.sources
    .filter((source) => source.id !== plan.realUid)
    .map((source) => source.id);
  console.log(
    `  ${plan.tenantId}/${plan.realUid} ← ${moves.join(', ') || 'PATCH'}` +
      ` | ${plan.email ?? 'sin correo'}` +
      (plan.createAccount ? ' | CREAR CUENTA Firebase' : ''),
  );
}

if (!APPLY) {
  console.log('\nDRY-RUN: no se escribió nada. Añade --apply para aplicar.');
  process.exit(0);
}

for (const plan of plans) {
  if (plan.createAccount) {
    await auth.createUser({
      email: plan.email,
      displayName: normName(plan.sources) || plan.email,
      password: randomBytes(32).toString('base64url'),
    });
    console.log(`  + cuenta creada: ${plan.email}`);
  }

  const targetRef = db
    .collection('tenants')
    .doc(plan.tenantId)
    .collection('users')
    .doc(plan.realUid);
  const targetSnapshot = await targetRef.get();
  const targetData = targetSnapshot.exists ? targetSnapshot.data() ?? {} : {};

  // Primero bajar los documentos viejos: el trigger quita la membership con
  // UID local. Después el write del UID real la vuelve a crear correctamente.
  for (const source of plan.sources) {
    if (source.id === plan.realUid) continue;
    await source.ref.delete();
  }

  const legacy = {};
  for (const source of plan.sources) Object.assign(legacy, source.data);
  const merged = { ...legacy, ...targetData };
  const createdAt = [targetData.createdAt, ...plan.sources.map((s) => s.data.createdAt)]
    .filter((value) => typeof value === 'string' && value.length > 0)
    .sort()[0];

  merged.uid = plan.realUid;
  merged.email = plan.email ?? merged.email;
  merged.name = merged.name || legacy.name || plan.email || '';
  merged.role = merged.role || legacy.role || '';
  merged.status = 'active';
  merged.createdAt = createdAt || now();
  merged.updatedAt = now();
  if (isLocalUid(merged.id)) merged.id = FieldValue.delete();

  await targetRef.set(merged, { merge: true });
  console.log(`  ✓ ${plan.tenantId}/${plan.realUid} reparado`);
}

console.log('\nReparación aplicada.');

function normName(sources) {
  for (const source of sources) {
    if (typeof source.data.name === 'string' && source.data.name.trim()) {
      return source.data.name.trim();
    }
  }
  return null;
}
