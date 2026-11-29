// Verificación manual de las callables del POS con un idToken real de Firebase.
// Uso: node scripts/verify-callables.mjs <email> <password> <tenantId> [callable]
// Solo hace lecturas: por defecto llama a getMyTenantProfile.
const API_KEY = 'AIzaSyBycOm9eJ1KlhTXwxUcaGx2ZZwvfE5TJns';
const REGION = 'us-central1';
const PROJECT = 'restaurante-mania-e47a0';

const [email, password, tenantId, callable = 'getMyTenantProfile'] =
  process.argv.slice(2);
if (!email || !password || !tenantId) {
  console.error(
    'Uso: node scripts/verify-callables.mjs <email> <password> <tenantId> [callable]',
  );
  process.exit(2);
}

const signIn = await fetch(
  `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${API_KEY}`,
  {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  },
);
if (!signIn.ok) {
  console.error('signInWithPassword falló:', await signIn.text());
  process.exit(1);
}
const { idToken, localId } = await signIn.json();

const response = await fetch(
  `https://${REGION}-${PROJECT}.cloudfunctions.net/${callable}`,
  {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${idToken}`,
    },
    body: JSON.stringify({ data: { tenantId } }),
  },
);
const body = await response.text();
console.log(`${callable}(${email} → ${localId}, ${tenantId}) -> ${response.status}`);
console.log(body);
