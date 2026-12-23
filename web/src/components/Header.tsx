"use client";

import Image from "next/image";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useState } from "react";
import {
  BellRing,
  House,
  Loader2,
  Menu as MenuIcon,
  MessageCircle,
  ShoppingBag,
  UserRound,
  UtensilsCrossed,
  X,
} from "lucide-react";
import type { RestaurantConfig } from "@/lib/restaurant-config";
import { whatsappUrl } from "@/lib/site";
import { useCart } from "./CartProvider";
import { getClientTenantId, tenantFetchHeaders, tenantStorageKey } from "@/lib/client-tenant";
import { withTenant } from "@/lib/tenants";
import { appendTableIntent, getStoredTableIntent, useTableIntentMesa } from "./TableIntentCapture";

const links = [
  { href: "/", label: "Inicio", icon: House },
  { href: "/menu", label: "Menú", icon: UtensilsCrossed },
  { href: "/cart", label: "Carrito", icon: ShoppingBag },
  { href: "/cuenta", label: "Mi cuenta", icon: UserRound },
];

export function Header({
  config,
  tenantId: serverTenantId,
}: {
  config: RestaurantConfig;
  tenantId: string;
}) {
  const pathname = usePathname();
  const { count, ready } = useCart();
  const [hasProfile, setHasProfile] = useState(false);
  const [open, setOpen] = useState(false);
  const [tenantId, setTenantId] = useState(serverTenantId);
  const [clientPathname, setClientPathname] = useState<string | null>(null);
  const tableMesa = useTableIntentMesa();
  const logoUrl = config.appearance.logoUrl;
  const waUrl = whatsappUrl(undefined, config.whatsapp, config.name);
  const [callState, setCallState] = useState<"idle" | "loading" | "sent" | "error">("idle");
  const [callMsg, setCallMsg] = useState<string | null>(null);

  useEffect(() => {
    if (!tableMesa) {
      setCallState("idle");
      setCallMsg(null);
    }
  }, [tableMesa]);

  async function callWaiter() {
    const intent = getStoredTableIntent();
    if (!intent) {
      setCallState("error");
      setCallMsg("La sesión de mesa expiró.");
      return;
    }
    setCallState("loading");
    setCallMsg(null);
    try {
      const res = await fetch("/api/table-call", {
        method: "POST",
        headers: { "Content-Type": "application/json", ...tenantFetchHeaders() },
        body: JSON.stringify({ mesa: intent.mesa, createdAt: intent.createdAt }),
      });
      const data = (await res.json().catch(() => null)) as { error?: string; ok?: boolean } | null;
      if (!res.ok) {
        setCallState("error");
        setCallMsg(data?.error || "No se pudo llamar al mesero.");
        return;
      }
      setCallState("sent");
      setCallMsg("Mesero notificado.");
      window.setTimeout(() => {
        setCallState("idle");
        setCallMsg(null);
      }, 4000);
    } catch {
      setCallState("error");
      setCallMsg("No se pudo llamar al mesero.");
    }
  }

  useEffect(() => {
    setTenantId(getClientTenantId());
  }, []);

  useEffect(() => {
    try {
      const raw = window.localStorage.getItem(
        tenantStorageKey(getClientTenantId(), "rm_customer_profile_v1"),
      );
      if (!raw) return;
      const p = JSON.parse(raw) as { customerPhone?: string; customerName?: string };
      const phone = (p.customerPhone ?? "").replace(/\D/g, "");
      if (phone.length > 5 || (p.customerName ?? "").trim().length >= 2) setHasProfile(true);
    } catch {
      /* ignore */
    }
  }, [pathname]);

  useEffect(() => setOpen(false), [pathname]);

  // Con rewrites, usePathname puede diferir entre servidor y navegador;
  // solo se usa después del mount para evitar hydration mismatch.
  useEffect(() => setClientPathname(pathname), [pathname]);

  const isActive = (href: string) => {
    if (!clientPathname) return false;
    const target = withTenant(href, tenantId);
    return href === "/"
      ? clientPathname === target
      : clientPathname.startsWith(target);
  };

  return (
    <>
      <header className="sticky top-0 z-40 border-b border-line/70 bg-surface/85 backdrop-blur-xl">
        <div className="mx-auto flex h-[4.5rem] max-w-6xl items-center justify-between gap-4 px-4 sm:px-6">
          <Link href={withTenant("/", tenantId)} className="group flex min-w-0 items-center gap-3">
            {logoUrl ? (
              <Image
                src={logoUrl}
                alt={`Logo de ${config.name}`}
                width={44}
                height={44}
                unoptimized={logoUrl.toLowerCase().includes(".gif")}
                className="h-10 w-10 shrink-0 rounded-2xl border border-line bg-surface-raised object-contain p-1 shadow-glow transition duration-300 group-hover:-rotate-6 group-hover:scale-105"
              />
            ) : (
              <span className="grid h-10 w-10 shrink-0 place-items-center rounded-2xl bg-brand text-white shadow-glow transition duration-300 group-hover:-rotate-6 group-hover:scale-105">
                <UtensilsCrossed size={20} aria-hidden />
              </span>
            )}
            <span className="truncate font-display text-lg font-bold leading-tight tracking-tight text-ink">
              {config.name}
              <span className="block text-[10px] font-semibold uppercase tracking-[0.18em] text-brand-strong">
                {config.city}
              </span>
            </span>
          </Link>

          <nav
            className="hidden items-center gap-1 rounded-full border border-line bg-surface-raised/80 p-1 text-sm font-semibold text-ink-soft md:flex"
            aria-label="Navegación principal"
          >
            {links.map((link) => {
              const active = isActive(link.href);
              const Icon = link.icon;
              return (
                <Link
                  key={link.href}
                  href={appendTableIntent(withTenant(link.href, tenantId), tableMesa)}
                  aria-current={active ? "page" : undefined}
                  className={`inline-flex items-center gap-2 rounded-full px-3.5 py-2 transition ${
                    active
                      ? "bg-brand text-white shadow-sm"
                      : "hover:bg-brand-50 hover:text-brand-strong"
                  }`}
                >
                  <Icon size={16} aria-hidden />
                  {link.label}
                  {link.href === "/cart" && ready && count > 0 ? (
                    <span className="grid h-5 min-w-5 place-items-center rounded-full bg-accent px-1 text-[11px] font-bold text-white">
                      {count}
                    </span>
                  ) : null}
                  {link.href === "/cuenta" && hasProfile ? (
                    <span
                      className="h-2 w-2 rounded-full bg-accent"
                      aria-label="Cliente registrado"
                    />
                  ) : null}
                </Link>
              );
            })}
          </nav>

          <div className="flex items-center gap-2">
            {tableMesa ? (
              <div className="relative">
                <button
                  type="button"
                  onClick={callWaiter}
                  disabled={callState === "loading"}
                  className="inline-flex h-10 items-center gap-2 rounded-full border border-brand-200 bg-brand-50 px-3 text-sm font-semibold text-brand-strong transition hover:bg-brand-100 disabled:cursor-not-allowed disabled:opacity-70"
                  aria-label={`Llamar mesero a la mesa ${tableMesa}`}
                  title="Llamar mesero"
                >
                  {callState === "loading" ? (
                    <Loader2 size={16} className="animate-spin" aria-hidden />
                  ) : (
                    <BellRing size={16} aria-hidden />
                  )}
                  <span className="max-[420px]:hidden">
                    {callState === "sent" ? "Avisado" : "Llamar mesero"}
                  </span>
                </button>
                {callMsg ? (
                  <span
                    role="status"
                    aria-live="polite"
                    className={`absolute right-0 top-[calc(100%+0.4rem)] z-50 whitespace-nowrap rounded-lg px-2 py-1 text-[11px] font-medium shadow-sm ${
                      callState === "error"
                        ? "bg-red-50 text-red-700 ring-1 ring-red-200"
                        : "bg-emerald-50 text-emerald-700 ring-1 ring-emerald-200"
                    }`}
                  >
                    {callMsg}
                  </span>
                ) : null}
              </div>
            ) : null}
            <a
              href={waUrl}
              target="_blank"
              rel="noopener noreferrer"
              className="hidden items-center gap-2 rounded-full bg-accent px-4 py-2 text-sm font-semibold text-white shadow-sm transition hover:-translate-y-0.5 hover:bg-accent-strong sm:inline-flex"
            >
              <MessageCircle size={16} aria-hidden />
              WhatsApp
            </a>
            <Link
              href={appendTableIntent(withTenant("/cart", tenantId), tableMesa)}
              className="relative grid h-10 w-10 place-items-center rounded-full border border-line bg-surface-raised text-ink transition hover:border-brand-300 md:hidden"
              aria-label={`Carrito, ${ready ? count : 0} productos`}
            >
              <ShoppingBag size={18} aria-hidden />
              {ready && count > 0 ? (
                <span className="absolute -right-1 -top-1 grid h-5 min-w-5 place-items-center rounded-full bg-brand px-1 text-[11px] font-bold text-white">
                  {count}
                </span>
              ) : null}
            </Link>
            <button
              type="button"
              onClick={() => setOpen((value) => !value)}
              className="grid h-10 w-10 place-items-center rounded-full border border-line bg-surface-raised text-ink md:hidden"
              aria-expanded={open}
              aria-controls="mobile-nav"
              aria-label={open ? "Cerrar menú" : "Abrir menú"}
            >
              {open ? <X size={18} /> : <MenuIcon size={18} />}
            </button>
          </div>
        </div>

        {open ? (
          <nav
            id="mobile-nav"
            className="border-t border-line bg-surface-raised px-4 pb-4 pt-2 md:hidden"
            aria-label="Navegación móvil"
          >
            <div className="grid gap-1">
              {links.map((link) => {
                const active = isActive(link.href);
                const Icon = link.icon;
                return (
                  <Link
                    key={link.href}
                    href={withTenant(link.href, tenantId)}
                    className={`flex items-center gap-3 rounded-xl px-3 py-2.5 text-sm font-semibold transition ${
                      active ? "bg-brand-50 text-brand-strong" : "text-ink-soft"
                    }`}
                  >
                    <Icon size={17} aria-hidden />
                    {link.label}
                    {link.href === "/cart" && ready && count > 0 ? (
                      <span className="ml-auto rounded-full bg-brand px-2 py-0.5 text-[11px] text-white">
                        {count}
                      </span>
                    ) : null}
                  </Link>
                );
              })}
              <a
                href={waUrl}
                target="_blank"
                rel="noopener noreferrer"
                className="mt-2 flex items-center gap-3 rounded-xl bg-accent px-3 py-2.5 text-sm font-semibold text-white"
              >
                <MessageCircle size={17} aria-hidden />
                Pedir por WhatsApp
              </a>
            </div>
          </nav>
        ) : null}
      </header>

      <a
        href={waUrl}
        target="_blank"
        rel="noopener noreferrer"
        aria-label={`Pedir por WhatsApp a ${config.name}`}
        className="fixed bottom-24 right-4 z-40 grid h-14 w-14 place-items-center rounded-full bg-[#25D366] text-white shadow-glow transition hover:scale-105 md:bottom-6 md:right-6"
      >
        <span
          aria-hidden
          className="absolute inset-0 rounded-full bg-[#25D366]/40 motion-safe:animate-ping"
        />
        <MessageCircle size={24} aria-hidden className="relative" />
      </a>
    </>
  );
}
