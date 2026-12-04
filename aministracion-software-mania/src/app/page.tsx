"use client";

import { useEffect, useMemo, useState } from "react";
import { signInWithEmailAndPassword, signOut } from "firebase/auth";
import { getFirebaseAuth } from "@/lib/firebase/client";
import { BILLING_STATUS_LABELS, DEFAULT_APP_VERSION_CONFIG, DEFAULT_BILLING_CONFIG, PLAN_TIER_LABELS, planPriceForTier, type AppVersionConfig, type BillingConfig, type BillingPeriod, type BillingStatus, type PlanTier, type TenantBillingRecord } from "@/lib/billing";

type AuditEntry = { id: string; tenantId: string; action: string; reason: string | null; note: string | null; actorEmail: string | null; createdAt: string; };
const PERIOD_LABELS: Record<BillingPeriod, string> = { monthly: "Mensual", quarterly: "Trimestral", annual: "Anual" };
const fmtDate = (v?: string | null) => { if (!v) return "-"; const d = new Date(v); return Number.isNaN(d.getTime()) ? "-" : d.toLocaleString("es-CO"); };
const toDateInput = (v?: string | null) => { if (!v) return ""; const d = new Date(v); if (Number.isNaN(d.getTime())) return ""; const p = (n: number) => String(n).padStart(2, "0"); return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`; };
const addDays = (date: Date, days: number) => { const d = new Date(date); d.setDate(d.getDate() + days); return d; };
const addMonths = (date: Date, months: number) => { const d = new Date(date); const day = d.getDate(); d.setMonth(d.getMonth() + months); if (d.getDate() < day) d.setDate(0); return d; };

async function api<T>(path: string, token: string, init?: RequestInit): Promise<T> {
  const res = await fetch(path, { ...init, headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}`, ...(init?.headers ?? {}) }, cache: "no-store" });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error((data as any).error || `Error ${res.status}`);
  return data as T;
}

export default function Page() {
  const [email, setEmail] = useState(""); const [password, setPassword] = useState("");
  const [token, setToken] = useState(""); const [userEmail, setUserEmail] = useState("");
  const [loading, setLoading] = useState(false); const [error, setError] = useState<string | null>(null);
  const [config, setConfig] = useState<BillingConfig>(DEFAULT_BILLING_CONFIG);
  const [appVersion, setAppVersion] = useState<AppVersionConfig>(DEFAULT_APP_VERSION_CONFIG);
  const [tenants, setTenants] = useState<TenantBillingRecord[]>([]); const [audit, setAudit] = useState<AuditEntry[]>([]);
  const [filter, setFilter] = useState("all"); const [q, setQ] = useState(""); const [selected, setSelected] = useState<TenantBillingRecord | null>(null);
  const [action, setAction] = useState<"trial"|"activate"|"free"|"grace"|"block"|"unblock">("trial");
  const [trialDays, setTrialDays] = useState(14); const [trialEnd, setTrialEnd] = useState("");
  const [period, setPeriod] = useState<BillingPeriod>("monthly"); const [tier, setTier] = useState<PlanTier>("premium"); const [startAt, setStartAt] = useState(toDateInput(new Date().toISOString()));
  const [activeUntil, setActiveUntil] = useState(""); const [price, setPrice] = useState(""); const [reason, setReason] = useState(""); const [note, setNote] = useState("");

  async function refresh(tok = token) {
    if (!tok) return; setLoading(true); setError(null);
    try {
      const [c, v, t, a] = await Promise.all([
        api<{ config: BillingConfig }>("/api/admin/config", tok),
        api<{ config: AppVersionConfig }>("/api/admin/app-version", tok),
        api<{ tenants: TenantBillingRecord[] }>("/api/admin/tenants", tok),
        api<{ entries: AuditEntry[] }>("/api/admin/audit?limit=50", tok),
      ]);
      setConfig(c.config); setAppVersion(v.config); setTenants(t.tenants); setAudit(a.entries);
    } catch (e: any) { setError(e.message || "Error cargando datos"); } finally { setLoading(false); }
  }

  async function login(e: React.FormEvent) {
    e.preventDefault(); setLoading(true); setError(null);
    try {
      const auth = getFirebaseAuth(); if (!auth) throw new Error("Firebase Auth no configurado. Revisa NEXT_PUBLIC_FIREBASE_*.");
      const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
      const tok = await cred.user.getIdToken(); setToken(tok); setUserEmail(cred.user.email ?? email.trim()); await refresh(tok);
    } catch (e: any) { setError(e.message || "No se pudo iniciar sesión"); } finally { setLoading(false); }
  }
  async function logout() { const auth = getFirebaseAuth(); if (auth) await signOut(auth).catch(() => {}); setToken(""); setUserEmail(""); setTenants([]); setAudit([]); }

  useEffect(() => { if (!selected) return; setAction("trial"); setTrialDays(config.trialDaysDefault ?? 14); setTrialEnd(""); setPeriod("monthly"); setTier((selected.subscription.tier as PlanTier) || "premium"); setStartAt(toDateInput(new Date().toISOString())); setActiveUntil(toDateInput(addMonths(new Date(), 1).toISOString())); setPrice((planPriceForTier(config, "monthly", (selected.subscription.tier as PlanTier) || "premium") ?? "").toString()); setReason(""); setNote(""); }, [selected, config]);
  useEffect(() => { if (action === "activate") { const months = period === "monthly" ? 1 : period === "quarterly" ? 3 : 12; const start = startAt ? new Date(startAt + "T00:00:00") : new Date(); setActiveUntil(toDateInput(addMonths(start, months).toISOString())); setPrice((planPriceForTier(config, period, tier) ?? "").toString()); } }, [action, period, tier, startAt, config]);

  const filtered = useMemo(() => tenants.filter((t) => (filter === "all" || t.effectiveStatus === filter) && (!q || `${t.name} ${t.tenantId}`.toLowerCase().includes(q.toLowerCase()))), [tenants, filter, q]);
  const counts = useMemo(() => { const c: Record<string, number> = { all: tenants.length, trialing: 0, active: 0, grace: 0, blocked: 0, free: 0 }; for (const t of tenants) c[t.effectiveStatus] = (c[t.effectiveStatus] ?? 0) + 1; return c; }, [tenants]);

  async function saveConfig() { setLoading(true); setError(null); try { const res = await api<{ config: BillingConfig }>("/api/admin/config", token, { method: "PATCH", body: JSON.stringify(config) }); setConfig(res.config); } catch (e: any) { setError(e.message); } finally { setLoading(false); } }
  async function saveAppVersion() { setLoading(true); setError(null); try { const res = await api<{ config: AppVersionConfig }>("/api/admin/app-version", token, { method: "PATCH", body: JSON.stringify(appVersion) }); setAppVersion(res.config); } catch (e: any) { setError(e.message); } finally { setLoading(false); } }
  async function applyAction() {
    if (!selected) return; setLoading(true); setError(null);
    try {
      const body: any = { tenantId: selected.tenantId, action, reason: reason || null, note: note || null };
      if (action === "trial") { if (trialEnd) body.trialEndsAt = new Date(trialEnd + "T23:59:59").toISOString(); else body.trialDays = trialDays; body.tier = tier; }
      if (action === "activate") { body.period = period; body.tier = tier; body.startAt = startAt ? new Date(startAt + "T00:00:00").toISOString() : new Date().toISOString(); body.activeUntil = activeUntil ? new Date(activeUntil + "T23:59:59").toISOString() : null; body.price = price !== "" ? Number(price) : null; }
      if (action === "free") { body.tier = tier; }
      await api("/api/admin/subscription", token, { method: "POST", body: JSON.stringify(body) }); setSelected(null); await refresh();
    } catch (e: any) { setError(e.message); } finally { setLoading(false); }
  }

  const preview = useMemo(() => {
    if (!selected) return ""; if (action === "trial") { const end = trialEnd ? new Date(trialEnd + "T23:59:59") : addDays(new Date(), trialDays); return `Prueba ${PLAN_TIER_LABELS[tier]} hasta ${fmtDate(end.toISOString())}`; }
    if (action === "activate") return `Plan ${PLAN_TIER_LABELS[tier]} ${PERIOD_LABELS[period]} activo hasta ${fmtDate(activeUntil ? new Date(activeUntil + "T23:59:59").toISOString() : null)}`;
    if (action === "free") return `Plan gratuito permanente (${PLAN_TIER_LABELS[tier]})`; if (action === "grace") return `Gracia por ${config.graceDaysDefault} días`; if (action === "block") return "Restaurante bloqueado"; if (action === "unblock") return "Restaurante reactivado"; return "";
  }, [selected, action, trialDays, trialEnd, period, tier, activeUntil, config.graceDaysDefault]);

  if (!token) {
    return <div className="mx-auto max-w-md px-6 py-20"><h1 className="text-3xl font-semibold">Administración Software Manía</h1><p className="mt-2 text-slate-400">Panel privado de suscripciones. No conectado a la web pública.</p><form onSubmit={login} className="mt-8 space-y-4 rounded-2xl border border-slate-800 bg-slate-900 p-6"><input className="w-full rounded-lg bg-slate-950 border border-slate-700 px-3 py-2" placeholder="Correo" value={email} onChange={e=>setEmail(e.target.value)} /><input className="w-full rounded-lg bg-slate-950 border border-slate-700 px-3 py-2" placeholder="Contraseña" type="password" value={password} onChange={e=>setPassword(e.target.value)} />{error && <div className="text-sm text-red-400">{error}</div>}<button disabled={loading} className="w-full rounded-lg bg-emerald-500 px-4 py-2 font-medium text-slate-950 disabled:opacity-50">{loading?"Entrando...":"Entrar"}</button></form></div>;
  }

  return <div className="mx-auto max-w-7xl px-6 py-8">
    <div className="flex flex-wrap items-center justify-between gap-4"><div><h1 className="text-3xl font-semibold">Administración Software Manía</h1><p className="text-slate-400">Suscripciones · {userEmail}</p></div><div className="flex gap-2"><button onClick={()=>refresh()} className="rounded-lg border border-slate-700 px-3 py-2 text-sm">Actualizar</button><button onClick={logout} className="rounded-lg border border-slate-700 px-3 py-2 text-sm">Salir</button></div></div>
    {error && <div className="mt-4 rounded-lg border border-red-800 bg-red-950/40 p-3 text-red-300">{error}</div>}
    <div className="mt-6 grid gap-3 sm:grid-cols-3 lg:grid-cols-6">{(["all","trialing","active","grace","blocked","free"] as const).map(k => <button key={k} onClick={()=>setFilter(k)} className={`rounded-xl border p-4 text-left ${filter===k?"border-emerald-500 bg-emerald-500/10":"border-slate-800 bg-slate-900"}`}><div className="text-sm text-slate-400">{k==="all"?"Total":BILLING_STATUS_LABELS[k as BillingStatus]}</div><div className="text-2xl font-semibold">{counts[k] ?? 0}</div></button>)}</div>

    <section className="mt-8 rounded-2xl border border-slate-800 bg-slate-900 p-5">
      <div className="flex flex-wrap items-center justify-between gap-3"><h2 className="text-xl font-semibold">Configuración general de suscripciones</h2><button onClick={saveConfig} disabled={loading} className="rounded-lg bg-emerald-500 px-4 py-2 text-sm font-medium text-slate-950 disabled:opacity-50">Guardar config</button></div>
      <div className="mt-4 grid gap-4 md:grid-cols-4"><label className="text-sm">Moneda<input className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={config.currency} onChange={e=>setConfig({...config,currency:e.target.value})} /></label><label className="text-sm">Prueba default (días)<input type="number" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={config.trialDaysDefault} onChange={e=>setConfig({...config,trialDaysDefault:Number(e.target.value)})} /></label><label className="text-sm">Gracia default (días)<input type="number" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={config.graceDaysDefault} onChange={e=>setConfig({...config,graceDaysDefault:Number(e.target.value)})} /></label></div>
    </section>

    <section className="mt-8 rounded-2xl border border-slate-800 bg-slate-900 p-5">
      <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="text-xl font-semibold">Configuración plan Premium</h2><p className="text-sm text-slate-400">Incluye inventario operativo (stock, pérdidas, disponibilidad por stock).</p></div><button onClick={saveConfig} disabled={loading} className="rounded-lg bg-emerald-500 px-4 py-2 text-sm font-medium text-slate-950 disabled:opacity-50">Guardar config</button></div>
      <div className="mt-4 grid gap-4 md:grid-cols-3">{(["monthly","quarterly","annual"] as BillingPeriod[]).map(p => <div key={p} className="rounded-xl border border-amber-500/30 bg-amber-500/5 p-4"><div className="font-medium">{PERIOD_LABELS[p]}</div><label className="mt-2 block text-sm">Precio Premium ({config.currency})<input type="number" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={config.plans[p].premiumPrice ?? ""} onChange={e=>setConfig({...config,plans:{...config.plans,[p]:{...config.plans[p],premiumPrice:e.target.value===""?null:Number(e.target.value)}}})} /></label><label className="mt-2 flex items-center gap-2 text-sm"><input type="checkbox" checked={config.plans[p].active} onChange={e=>setConfig({...config,plans:{...config.plans,[p]:{...config.plans[p],active:e.target.checked}}})} />Activo</label></div>)}</div>
    </section>

    <section className="mt-8 rounded-2xl border border-slate-800 bg-slate-900 p-5">
      <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="text-xl font-semibold">Configuración plan Básico</h2><p className="text-sm text-slate-400">Sin inventario operativo (no descuenta stock, no bloquea por stock, no gestiona pérdidas).</p></div><button onClick={saveConfig} disabled={loading} className="rounded-lg bg-emerald-500 px-4 py-2 text-sm font-medium text-slate-950 disabled:opacity-50">Guardar config</button></div>
      <div className="mt-4 grid gap-4 md:grid-cols-3">{(["monthly","quarterly","annual"] as BillingPeriod[]).map(p => <div key={p} className="rounded-xl border border-slate-700 bg-slate-950/40 p-4"><div className="font-medium">{PERIOD_LABELS[p]}</div><label className="mt-2 block text-sm">Precio Básico ({config.currency})<input type="number" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={config.plans[p].basicPrice ?? ""} onChange={e=>setConfig({...config,plans:{...config.plans,[p]:{...config.plans[p],basicPrice:e.target.value===""?null:Number(e.target.value)}}})} /></label><label className="mt-2 flex items-center gap-2 text-sm"><input type="checkbox" checked={config.plans[p].active} onChange={e=>setConfig({...config,plans:{...config.plans,[p]:{...config.plans[p],active:e.target.checked}}})} />Activo</label></div>)}</div>
    </section>

    <section className="mt-8 rounded-2xl border border-slate-800 bg-slate-900 p-5">
      <div className="flex flex-wrap items-center justify-between gap-3"><h2 className="text-xl font-semibold">Versión APK</h2><button onClick={saveAppVersion} disabled={loading} className="rounded-lg bg-emerald-500 px-4 py-2 text-sm font-medium text-slate-950 disabled:opacity-50">Guardar versión</button></div>
      <p className="mt-1 text-sm text-slate-400">Controla bloqueo obligatorio (build &lt; mínima) y aviso opcional (build &lt; última).</p>
      <div className="mt-4 grid gap-4 md:grid-cols-4">
        <label className="text-sm">Última build<input type="number" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={appVersion.latestBuildNumber} onChange={e=>setAppVersion({...appVersion,latestBuildNumber:Number(e.target.value)})} /></label>
        <label className="text-sm">Build mínima soportada<input type="number" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={appVersion.minSupportedBuildNumber} onChange={e=>setAppVersion({...appVersion,minSupportedBuildNumber:Number(e.target.value)})} /></label>
        <label className="text-sm">Última versión<label className="sr-only">Última versión</label><input className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={appVersion.latestVersion} onChange={e=>setAppVersion({...appVersion,latestVersion:e.target.value})} /></label>
        <label className="text-sm md:col-span-1">URL descarga APK<input className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={appVersion.downloadUrl} onChange={e=>setAppVersion({...appVersion,downloadUrl:e.target.value})} /></label>
      </div>
      <div className="mt-4 grid gap-4 md:grid-cols-2">
        <label className="text-sm">Mensaje bloqueo obligatorio<input className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={appVersion.forceMessage} onChange={e=>setAppVersion({...appVersion,forceMessage:e.target.value})} /></label>
        <label className="text-sm">Mensaje actualización opcional<input className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={appVersion.optionalMessage} onChange={e=>setAppVersion({...appVersion,optionalMessage:e.target.value})} /></label>
      </div>
    </section>

    <section className="mt-8 rounded-2xl border border-slate-800 bg-slate-900 p-5">
      <div className="flex flex-wrap items-center justify-between gap-3"><h2 className="text-xl font-semibold">Restaurantes</h2><input className="rounded-lg bg-slate-950 border border-slate-700 px-3 py-2 text-sm" placeholder="Buscar tenant..." value={q} onChange={e=>setQ(e.target.value)} /></div>
      <div className="mt-4 overflow-x-auto"><table className="w-full text-sm"><thead className="text-left text-slate-400"><tr><th className="py-2">Restaurante</th><th>Estado</th><th>Tier</th><th>Plan</th><th>Vence / termina</th><th>Bloqueo / gracia</th><th>Días</th><th>Precio</th><th>Motivo / Nota</th><th></th></tr></thead><tbody>{filtered.map(t => { const vence = t.effectiveStatus === "trialing" ? t.subscription.trialEndsAt : t.effectiveStatus === "active" ? t.subscription.activeUntil : t.effectiveStatus === "grace" ? t.subscription.graceEndsAt : null; return <tr key={t.tenantId} className="border-t border-slate-800"><td className="py-3"><div className="font-medium">{t.name}</div><div className="text-xs text-slate-500">{t.tenantId}</div>{!t.hasSubscription && <div className="mt-1 text-[11px] text-amber-400">Sin suscripción registrada (legacy activo)</div>}</td><td><span className="rounded-full border border-slate-700 px-2 py-1 text-xs">{BILLING_STATUS_LABELS[t.effectiveStatus]}</span></td><td><span className={`rounded-full px-2 py-1 text-xs ${t.subscription.tier === "basic" ? "bg-slate-800 text-slate-200" : "bg-amber-500/15 text-amber-300"}`}>{PLAN_TIER_LABELS[t.subscription.tier] ?? "Premium"}</span></td><td>{t.subscription.plan ? PERIOD_LABELS[t.subscription.plan as BillingPeriod] ?? t.subscription.plan : "-"}</td><td>{fmtDate(vence)}</td><td>{t.effectiveStatus === "blocked" ? <span className="text-red-400">{fmtDate(t.subscription.blockedAt) || "Bloqueado"}</span> : t.effectiveStatus === "grace" ? <span className="text-amber-400">{fmtDate(t.subscription.graceEndsAt)}</span> : "-"}</td><td>{typeof t.daysRemaining === "number" ? <span className={t.daysRemaining <= 3 ? "text-red-400 font-medium" : t.daysRemaining <= 7 ? "text-amber-400 font-medium" : "text-slate-300"}>{t.daysRemaining}d</span> : "-"}</td><td>{typeof t.subscription.price === "number" ? (t.subscription.currency || "COP") + " $" + t.subscription.price : "-"}</td><td className="max-w-[220px]"><div className="truncate text-xs text-slate-300" title={t.subscription.reason || ""}>{t.subscription.reason || "-"}</div><div className="truncate text-[11px] text-slate-500" title={t.subscription.note || ""}>{t.subscription.note || ""}</div></td><td><button onClick={()=>setSelected(t)} className="rounded-lg border border-slate-700 px-3 py-1.5">Gestionar</button></td></tr>; })}</tbody></table></div>
    </section>

    <section className="mt-8 rounded-2xl border border-slate-800 bg-slate-900 p-5"><h2 className="text-xl font-semibold">Auditoría reciente</h2><div className="mt-4 space-y-2">{audit.map(a => <div key={a.id} className="rounded-lg border border-slate-800 p-3 text-sm"><div className="flex flex-wrap justify-between gap-2"><span className="font-medium">{a.action} · {a.tenantId}</span><span className="text-slate-500">{fmtDate(a.createdAt)}</span></div><div className="text-slate-400">{a.actorEmail ?? "sistema"} {a.note ? `· ${a.note}` : ""} {a.reason ? `· ${a.reason}` : ""}</div></div>)}{audit.length===0 && <div className="text-slate-500 text-sm">Sin registros.</div>}</div></section>

    {selected && <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"><div className="max-h-[90vh] w-full max-w-3xl overflow-auto rounded-2xl border border-slate-700 bg-slate-900 p-6"><div className="flex items-start justify-between gap-4"><div><h3 className="text-xl font-semibold">Gestionar: {selected.name}</h3><p className="text-slate-400 text-sm">{selected.tenantId} · {BILLING_STATUS_LABELS[selected.effectiveStatus]}</p>{!selected.hasSubscription && <p className="mt-1 text-xs text-amber-400">Sin suscripción registrada: se trata como legacy activo hasta asignar plan/prueba.</p>}</div><button onClick={()=>setSelected(null)} className="text-slate-400">Cerrar</button></div>
      <div className="mt-4 grid gap-2 sm:grid-cols-4 text-sm"><div className="rounded-lg border border-slate-800 bg-slate-950 p-3"><div className="text-slate-500">Días restantes</div><div className="font-semibold">{typeof selected.daysRemaining === "number" ? `${selected.daysRemaining} días` : "-"}</div></div><div className="rounded-lg border border-slate-800 bg-slate-950 p-3"><div className="text-slate-500">Trial termina</div><div className="font-semibold">{fmtDate(selected.subscription.trialEndsAt)}</div></div><div className="rounded-lg border border-slate-800 bg-slate-950 p-3"><div className="text-slate-500">Activo hasta</div><div className="font-semibold">{fmtDate(selected.subscription.activeUntil)}</div></div><div className="rounded-lg border border-slate-800 bg-slate-950 p-3"><div className="text-slate-500">Gracia / bloqueo</div><div className="font-semibold">{selected.effectiveStatus === "blocked" ? fmtDate(selected.subscription.blockedAt) || "Bloqueado" : fmtDate(selected.subscription.graceEndsAt)}</div></div></div>
      <div className="mt-2 grid gap-2 sm:grid-cols-4 text-sm"><div className="rounded-lg border border-slate-800 bg-slate-950 p-3"><div className="text-slate-500">Tier</div><div className="font-semibold">{PLAN_TIER_LABELS[selected.subscription.tier] ?? "Premium"}</div></div><div className="rounded-lg border border-slate-800 bg-slate-950 p-3"><div className="text-slate-500">Precio (informativo)</div><div className="font-semibold">{typeof selected.subscription.price === "number" ? (selected.subscription.currency || "COP") + " $" + selected.subscription.price : "-"}</div></div><div className="rounded-lg border border-slate-800 bg-slate-950 p-3"><div className="text-slate-500">Motivo</div><div className="font-semibold break-words">{selected.subscription.reason || "-"}</div></div><div className="rounded-lg border border-slate-800 bg-slate-950 p-3"><div className="text-slate-500">Nota interna</div><div className="font-semibold break-words">{selected.subscription.note || "-"}</div></div></div>
      <div className="mt-4 grid gap-2 sm:grid-cols-3">{(["trial","activate","free","grace","block","unblock"] as const).map(a => <button key={a} onClick={()=>setAction(a)} className={`rounded-lg border px-3 py-2 text-sm ${action===a?"border-emerald-500 bg-emerald-500/10":"border-slate-700"}`}>{a==="trial"?"Establecer prueba":a==="activate"?"Activar suscripción":a==="free"?"Plan gratis permanente":a==="grace"?"Dar gracia":a==="block"?"Bloquear":"Desbloquear"}</button>)}</div>
      <div className="mt-4"><div className="text-sm text-slate-400 mb-2">Plan a usar (tier/capacidad)</div><div className="flex flex-wrap gap-2">{(["basic","premium"] as PlanTier[]).map(t => <button key={t} onClick={()=>setTier(t)} className={`rounded border px-3 py-1.5 text-sm ${tier===t?"border-emerald-500 bg-emerald-500/10":"border-slate-700"}`}>{PLAN_TIER_LABELS[t]}{t==="basic"?" (sin inventario)":" (con inventario)"}</button>)}</div><div className="mt-1 text-xs text-slate-500">Selecciona el plan y luego aplica la acción (prueba, activar, gratis, etc.).</div></div>
      {action==="trial" && <div className="mt-4 space-y-3"><div className="flex flex-wrap gap-2">{[7,14,30,60].map(d => <button key={d} onClick={()=>{setTrialDays(d); setTrialEnd("");}} className={`rounded border px-3 py-1.5 text-sm ${!trialEnd && trialDays===d?"border-emerald-500":"border-slate-700"}`}>{d} días</button>)}</div><label className="block text-sm">Personalizado (días)<input type="number" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={trialDays} onChange={e=>{setTrialDays(Number(e.target.value)); setTrialEnd("");}} /></label><label className="block text-sm">O fecha fin<input type="date" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={trialEnd} onChange={e=>setTrialEnd(e.target.value)} /></label></div>}
      {action==="activate" && <div className="mt-4 space-y-3"><div className="flex flex-wrap gap-2">{(["monthly","quarterly","annual"] as BillingPeriod[]).map(p => <button key={p} onClick={()=>setPeriod(p)} className={`rounded border px-3 py-1.5 text-sm ${period===p?"border-emerald-500":"border-slate-700"}`}>{PERIOD_LABELS[p]}</button>)}</div><label className="block text-sm">Fecha inicio<input type="date" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={startAt} onChange={e=>setStartAt(e.target.value)} /></label><label className="block text-sm">Activo hasta<input type="date" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={activeUntil} onChange={e=>setActiveUntil(e.target.value)} /></label><label className="block text-sm">Precio ({config.currency}, informativo)<input type="number" className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={price} onChange={e=>setPrice(e.target.value)} /></label></div>}
      <div className="mt-4 grid gap-3 md:grid-cols-2"><label className="block text-sm">Motivo<input className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={reason} onChange={e=>setReason(e.target.value)} /></label><label className="block text-sm">Nota interna<input className="mt-1 w-full rounded bg-slate-950 border border-slate-700 px-2 py-2" value={note} onChange={e=>setNote(e.target.value)} /></label></div>
      <div className="mt-4 rounded-lg border border-slate-800 bg-slate-950 p-3 text-sm text-slate-300">Vista previa: {preview}</div>
      <div className="mt-5 flex justify-end gap-2"><button onClick={()=>setSelected(null)} className="rounded-lg border border-slate-700 px-4 py-2">Cancelar</button><button onClick={applyAction} disabled={loading} className="rounded-lg bg-emerald-500 px-4 py-2 font-medium text-slate-950 disabled:opacity-50">{loading?"Guardando...":"Confirmar cambio"}</button></div>
    </div></div>}
  </div>;
}
