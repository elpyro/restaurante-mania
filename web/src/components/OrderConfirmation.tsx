"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import {
  Bell,
  BellOff,
  CircleCheck,
  Clock,
  House,
  MapPin,
  MessageCircle,
  ReceiptText,
  Search,
  Star,
  Wallet,
} from "lucide-react";
import { formatCOP, formatDateTime } from "@/lib/format";
import { safeEmoji } from "@/lib/safe-emoji";
import { selectedOptionsLabel } from "@/lib/cart";
import {
  ORDER_STATUS_LABELS,
  ORDER_TYPE_LABELS,
  PAYMENT_METHOD_LABELS,
  type Order,
  type OrderStatus,
} from "@/lib/types";
import { whatsappUrl } from "@/lib/site";
import { DEFAULT_TENANT_ID, withTenant } from "@/lib/tenants";
import {
  getClientTenantId,
  tenantFetchHeaders,
  tenantStorageKey,
} from "@/lib/client-tenant";

function timelineFor(type: Order["type"]): OrderStatus[] {
  return type === "delivery"
    ? ["pending", "confirmed", "preparing", "ready", "sent"]
    : ["pending", "confirmed", "preparing", "ready", "delivered"];
}

function readStoredOrder(id: string): Order | null {
  try {
    const direct = window.sessionStorage.getItem(
      tenantStorageKey(getClientTenantId(), `rm_order_${id}`),
    );
    if (direct) return JSON.parse(direct) as Order;
    const raw = window.localStorage.getItem(
      tenantStorageKey(getClientTenantId(), "rm_orders_v1"),
    );
    if (!raw) return null;
    const orders = JSON.parse(raw) as Order[];
    return orders.find((order) => order.id === id) ?? null;
  } catch {
    return null;
  }
}

const SOUND_PREF_KEY = "rm_order_status_sound_v1";

type AudioCtxWindow = Window & {
  webkitAudioContext?: typeof AudioContext;
};

let sharedAudioCtx: AudioContext | null = null;

function getAudioContext(): AudioContext | null {
  if (typeof window === "undefined") return null;
  const Ctx = window.AudioContext || (window as unknown as AudioCtxWindow).webkitAudioContext;
  if (!Ctx) return null;
  if (!sharedAudioCtx || sharedAudioCtx.state === "closed") {
    sharedAudioCtx = new Ctx();
  }
  return sharedAudioCtx;
}

async function playStatusChime(kind: "progress" | "cancelled" = "progress"): Promise<void> {
  const ctx = getAudioContext();
  if (!ctx) return;
  if (ctx.state === "suspended") {
    try {
      await ctx.resume();
    } catch {
      return;
    }
  }

  // Vibración en móviles compatibles (complemento, no reemplaza el sonido).
  try {
    if (typeof navigator !== "undefined" && "vibrate" in navigator) {
      navigator.vibrate(
        kind === "cancelled"
          ? [220, 100, 220, 100, 320]
          : [180, 90, 180, 90, 280],
      );
    }
  } catch {
    /* ignore */
  }

  const now = ctx.currentTime;
  const master = ctx.createGain();
  master.connect(ctx.destination);
  master.gain.setValueAtTime(0.0001, now);
  master.gain.linearRampToValueAtTime(1, now + 0.01);

  // 3 ráfagas audibles y separadas (bien notorias).
  const bursts = 3;
  const burstGap = 0.55;
  const burstDur = 0.28;

  for (let b = 0; b < bursts; b++) {
    const start = now + b * burstGap;
    const end = start + burstDur;
    const up = kind !== "cancelled";
    const f0 = up ? 740 : 520;
    const f1 = up ? 1480 : 260;

    // Tono principal con barrido de frecuencia (tipo alerta).
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = "square";
    osc.frequency.setValueAtTime(f0, start);
    osc.frequency.exponentialRampToValueAtTime(f1, end);
    osc.connect(gain);
    gain.connect(master);
    gain.gain.setValueAtTime(0.0001, start);
    gain.gain.linearRampToValueAtTime(0.22, start + 0.015);
    gain.gain.setValueAtTime(0.22, end - 0.04);
    gain.gain.exponentialRampToValueAtTime(0.0001, end);
    osc.start(start);
    osc.stop(end + 0.02);

    // Capa extra para presencia (armónico).
    const osc2 = ctx.createOscillator();
    const gain2 = ctx.createGain();
    osc2.type = "triangle";
    osc2.frequency.setValueAtTime(f0 * 1.5, start);
    osc2.frequency.exponentialRampToValueAtTime(f1 * 1.5, end);
    osc2.connect(gain2);
    gain2.connect(master);
    gain2.gain.setValueAtTime(0.0001, start);
    gain2.gain.linearRampToValueAtTime(0.12, start + 0.015);
    gain2.gain.exponentialRampToValueAtTime(0.0001, end);
    osc2.start(start);
    osc2.stop(end + 0.02);
  }

  const totalEnd = now + (bursts - 1) * burstGap + burstDur + 0.05;
  master.gain.setValueAtTime(1, totalEnd - 0.03);
  master.gain.exponentialRampToValueAtTime(0.0001, totalEnd);
}

function notifyStatusChange(statusLabel: string, orderCode: string): void {
  try {
    if (typeof window === "undefined" || !("Notification" in window)) return;
    if (Notification.permission !== "granted") return;
    if (document.visibilityState === "visible") return;
    const n = new Notification(`Pedido ${orderCode}: ${statusLabel}`, {
      body: "El estado de tu pedido cambió.",
      tag: `rm-order-status-${orderCode}`,
      silent: false,
    });
    setTimeout(() => n.close(), 6000);
  } catch {
    /* ignore */
  }
}

interface Props {
  id: string;
  whatsapp: string;
  restaurantName: string;
  googlePlaceUrl?: string | null;
}

export function OrderConfirmation({ id, whatsapp, restaurantName, googlePlaceUrl }: Props) {
  const [tenantId, setTenantId] = useState(DEFAULT_TENANT_ID);
  const [order, setOrder] = useState<Order | null>(null);
  useEffect(() => { setTenantId(getClientTenantId()); }, []);
  const [loading, setLoading] = useState(true);
  const [soundEnabled, setSoundEnabled] = useState(false);
  const prevStatusRef = useRef<OrderStatus | null>(null);
  const statusBaselineReadyRef = useRef(false);

  useEffect(() => {
    try {
      setSoundEnabled(window.localStorage.getItem(SOUND_PREF_KEY) === "1");
    } catch {
      /* ignore */
    }
  }, []);

  const toggleSound = async () => {
    const next = !soundEnabled;
    setSoundEnabled(next);
    try {
      window.localStorage.setItem(SOUND_PREF_KEY, next ? "1" : "0");
    } catch {
      /* ignore */
    }
    if (next) {
      // Gesto del usuario: desbloquea audio y da feedback audible.
      void playStatusChime("progress");
      // Opcional: permiso para notificación del sistema cuando la pestaña esté en segundo plano.
      try {
        if (typeof window !== "undefined" && "Notification" in window && Notification.permission === "default") {
          await Notification.requestPermission();
        }
      } catch {
        /* ignore */
      }
    }
  };

  useEffect(() => {
    let cancelled = false;
    let firstFetchDone = false;

    const fetchOrder = async () => {
      try {
        const response = await fetch(`/api/orders/${encodeURIComponent(id)}`, {
          cache: "no-store",
          headers: tenantFetchHeaders(),
        });
        if (!response.ok) return;
        const payload = (await response.json()) as { order?: Order };
        if (!cancelled && payload.order) {
          // La vista pública omite datos personales; conservamos los ya conocidos.
          setOrder((prev) => {
            const next = { ...(prev ?? {}), ...payload.order } as Order;
            if (!statusBaselineReadyRef.current) {
              prevStatusRef.current = next.status;
              statusBaselineReadyRef.current = true;
            }
            return next;
          });
        }
      } catch {
        // Mantener el último estado conocido si falla el polling.
      } finally {
        firstFetchDone = true;
        if (!cancelled) setLoading(false);
      }
    };

    const stored = readStoredOrder(id);
    if (stored) {
      // Establece base local; el primer fetch confirmará/actualizará sin sonar.
      prevStatusRef.current = stored.status;
      statusBaselineReadyRef.current = true;
      setOrder(stored);
      setLoading(false);
    }

    void fetchOrder();
    const timer = window.setInterval(() => {
      if (document.visibilityState === "visible") void fetchOrder();
    }, 25000);

    // Sin bajar el polling: refrescar apenas el usuario vuelva a la pestaña.
    const onVisible = () => {
      if (document.visibilityState === "visible") void fetchOrder();
    };
    const onFocus = () => void fetchOrder();
    window.addEventListener("visibilitychange", onVisible);
    window.addEventListener("focus", onFocus);

    return () => {
      cancelled = true;
      void firstFetchDone;
      window.clearInterval(timer);
      window.removeEventListener("visibilitychange", onVisible);
      window.removeEventListener("focus", onFocus);
    };
  }, [id]);

  useEffect(() => {
    const status = order?.status;
    if (!status) return;
    if (!statusBaselineReadyRef.current) {
      prevStatusRef.current = status;
      statusBaselineReadyRef.current = true;
      return;
    }
    if (prevStatusRef.current !== status) {
      const prev = prevStatusRef.current;
      prevStatusRef.current = status;
      if (soundEnabled && prev !== null) {
        void playStatusChime(status === "cancelled" ? "cancelled" : "progress");
        notifyStatusChange(ORDER_STATUS_LABELS[status], order.code);
      }
    }
  }, [order?.status, order?.code, soundEnabled]);

  if (loading && !order) {
    return <div className="skeleton h-72" />;
  }

  if (!order) {
    return (
      <div className="surface-card border-dashed p-12 text-center">
        <span className="mx-auto grid h-16 w-16 place-items-center rounded-3xl bg-brand-50 text-brand">
          <Search size={28} aria-hidden />
        </span>
        <h2 className="mt-4 font-display text-2xl font-bold text-ink">
          No encontramos ese pedido
        </h2>
        <p className="mt-2 text-sm text-ink-muted">
          Puede que el enlace haya expirado. Escríbenos por WhatsApp y lo
          revisamos contigo.
        </p>
        <div className="mt-6 flex flex-wrap justify-center gap-3">
          <Link
            href={withTenant("/menu", tenantId)}
            className="btn-primary"
          >
            Volver al menú
          </Link>
          <a
            href={whatsappUrl(undefined, whatsapp, restaurantName)}
            target="_blank"
            rel="noopener noreferrer"
            className="rounded-full border border-line px-5 py-2.5 text-sm font-semibold text-ink-soft hover:bg-surface-muted"
          >
            WhatsApp
          </a>
        </div>
      </div>
    );
  }

  const timeline = timelineFor(order.type);
  const currentIndex = timeline.indexOf(order.status);
  const cancelled = order.status === "cancelled";
  const allDone =
    !cancelled &&
    (order.status === "sent" ||
      order.status === "delivered" ||
      currentIndex === timeline.length - 1);
  const customerName = order.customerName?.trim() || "Cliente";
  const firstName = customerName.split(" ")[0] || "Cliente";
  const message = `Hola, acabo de hacer el pedido ${order.code} a nombre de ${customerName}. Total: ${formatCOP(order.total)}.`;

  return (
    <div className="space-y-6">
      <section className="relative overflow-hidden rounded-4xl border border-accent-soft bg-gradient-to-br from-accent-soft to-surface-raised p-6 sm:p-8">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div>
            <p className="inline-flex items-center gap-2 rounded-full bg-accent px-3 py-1 text-xs font-bold uppercase tracking-wide text-white">
              <CircleCheck size={13} aria-hidden /> Pedido recibido
            </p>
            <h2 className="mt-3 font-display text-3xl font-bold text-ink">
              ¡Gracias, {firstName}!
            </h2>
            <p className="mt-2 text-sm text-ink-soft">
              Tu pedido <strong>{order.code}</strong> quedó registrado. Activa las
              notificaciones para avisarte en tiempo real.
            </p>
          </div>
          <div className="rounded-2xl border border-accent-soft bg-surface-raised p-4 text-sm">
            <p className="text-ink-muted">Total del pedido</p>
            <p className="text-2xl font-bold text-brand-700">
              {formatCOP(order.total)}
            </p>
            <p className="mt-1 text-xs text-ink-muted">
              {PAYMENT_METHOD_LABELS[order.paymentMethod]} · {ORDER_TYPE_LABELS[order.type]}
            </p>
          </div>
        </div>

        <a
          href={whatsappUrl(message, whatsapp, restaurantName)}
          target="_blank"
          rel="noopener noreferrer"
          className="btn-primary mt-5"
        >
          <MessageCircle size={16} aria-hidden /> Enviar comprobante por WhatsApp
        </a>
      </section>

      <section className="surface-card p-5">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <h3 className="inline-flex items-center gap-2 font-display text-lg font-bold text-ink">
            <Clock size={17} className="text-brand" aria-hidden /> Estado del pedido
          </h3>
          <button
            type="button"
            onClick={() => void toggleSound()}
            className={`relative inline-flex items-center gap-2 rounded-full px-4 py-2 text-sm font-semibold transition ${
              soundEnabled
                ? "border border-brand-200 bg-brand-50 text-brand-800"
                : "bg-brand text-white shadow-lg shadow-brand/25 ring-2 ring-brand-200 hover:bg-brand-strong"
            }`}
            aria-pressed={soundEnabled}
            aria-label={soundEnabled ? "Desactivar sonido de estado" : "Activar sonido de estado"}
            title={soundEnabled ? "Sonido activado para cambios de estado" : "Activa el sonido para avisarte cuando cambie el estado"}
          >
            {!soundEnabled && (
              <span className="absolute -right-0.5 -top-0.5 flex h-3 w-3">
                <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-accent opacity-75" />
                <span className="relative inline-flex h-3 w-3 rounded-full bg-accent" />
              </span>
            )}
            {soundEnabled ? <Bell size={16} aria-hidden /> : <Bell size={16} aria-hidden />}
            {soundEnabled ? "Sonido activado" : "Activar notificaciones"}
          </button>
        </div>
        {cancelled ? (
          <p className="mt-3 rounded-xl bg-rose-50 px-4 py-3 text-sm font-medium text-rose-700">
            Este pedido fue cancelado. Contáctanos si necesitas ayuda.
          </p>
        ) : (
          <ol className="mt-4 grid gap-3 sm:grid-cols-5">
            {timeline.map((status, index) => {
              const done = allDone || index <= currentIndex;
              return (
                <li key={status} className="flex items-center gap-2 sm:flex-col sm:text-center">
                  <span
                    className={`grid h-8 w-8 shrink-0 place-items-center rounded-full text-xs font-bold ${
                      done
                        ? "bg-accent text-white"
                        : "bg-surface-muted text-ink-400"
                    }`}
                  >
                    {done ? "✓" : index + 1}
                  </span>
                  <span
                    className={`text-xs font-medium ${
                      done ? "text-ink" : "text-ink-muted"
                    }`}
                  >
                    {ORDER_STATUS_LABELS[status]}
                  </span>
                </li>
              );
            })}
          </ol>
        )}
        <p className="mt-4 text-xs text-ink-muted">
          Creado el {formatDateTime(order.createdAt)}. Estado actual:{" "}
          <strong>{ORDER_STATUS_LABELS[order.status]}</strong>.
        </p>
      </section>

      {googlePlaceUrl ? (
        <section className="surface-card flex flex-col items-start gap-4 p-5 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <h3 className="inline-flex items-center gap-2 font-display text-lg font-bold text-ink">
              <Star size={17} className="text-brand" aria-hidden /> Mientras esperas
            </h3>
            <p className="mt-1 text-sm text-ink-muted">
              ¿Te gusta nuestro servicio? Puedes calificar nuestro restaurante en Google.
            </p>
          </div>
          <a
            href={googlePlaceUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="btn-primary shrink-0"
          >
            <Star size={16} aria-hidden /> Calificar en Google
          </a>
        </section>
      ) : null}

      <div className="grid gap-6 md:grid-cols-2">
        <section className="surface-card p-5">
          <h3 className="inline-flex items-center gap-2 font-display text-lg font-bold text-ink">
            <ReceiptText size={17} className="text-brand" aria-hidden /> Productos
          </h3>
          <ul className="mt-3 divide-y divide-stone-100 text-sm">
            {order.items.map((item, index) => {
              const itemKey =
                item.menuItemId ||
                (item as unknown as { id?: string }).id ||
                `${item.name}-${index}`;
              const imageUrl =
                item.imageUrl || (item as unknown as { image?: string }).image;
              return (
                <li key={itemKey} className="flex justify-between gap-3 py-2">
                  <span className="flex items-center gap-2 text-ink-soft">
                    {imageUrl ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={imageUrl}
                        alt={item.name}
                        className="h-9 w-9 rounded-lg object-cover"
                      />
                    ) : item.emoji?.trim() ? (
                      <span className="text-xl">{safeEmoji(item.emoji)}</span>
                    ) : null}
                    <span>
                      {item.quantity} × {item.name}
                      {selectedOptionsLabel(item.selectedOptions) ? (
                        <span className="block text-[11px] text-ink-muted">
                          {selectedOptionsLabel(item.selectedOptions)}
                        </span>
                      ) : null}
                    </span>
                  </span>
                  <span className="whitespace-nowrap font-medium text-ink">
                    {formatCOP(item.price * item.quantity)}
                  </span>
                </li>
              );
            })}
          </ul>
          <div className="mt-3 flex justify-between border-t border-line pt-3 text-base font-bold">
            <span>Total</span>
            <span className="text-brand-700">{formatCOP(order.total)}</span>
          </div>
          {order.notes ? (
            <p className="mt-3 rounded-xl bg-surface-muted px-3 py-2 text-xs text-ink-soft">
              <strong>Notas:</strong> {order.notes}
            </p>
          ) : null}
        </section>

        <section className="surface-card p-5">
          <h3 className="inline-flex items-center gap-2 font-display text-lg font-bold text-ink">
            <MapPin size={17} className="text-brand" aria-hidden /> Entrega
          </h3>
          <dl className="mt-3 space-y-2 text-sm">
            <div className="flex justify-between gap-3">
              <dt className="text-ink-muted">Modalidad</dt>
              <dd className="font-medium text-ink">{ORDER_TYPE_LABELS[order.type]}</dd>
            </div>
            {order.tableNumber ? (
              <div className="flex justify-between gap-3">
                <dt className="text-ink-muted">Mesa</dt>
                <dd className="font-medium text-ink">{order.tableNumber}</dd>
              </div>
            ) : null}
            {order.deliveryAddress ? (
              <div className="flex justify-between gap-3">
                <dt className="text-ink-muted">Dirección</dt>
                <dd className="text-right font-medium text-ink">{order.deliveryAddress}</dd>
              </div>
            ) : null}
            {order.customerPhone ? (
              <div className="flex justify-between gap-3">
                <dt className="text-ink-muted">Teléfono</dt>
                <dd className="font-medium text-ink">{order.customerPhone}</dd>
              </div>
            ) : null}
            <div className="flex justify-between gap-3">
              <dt className="inline-flex items-center gap-1.5 text-ink-muted">
                <Wallet size={13} aria-hidden /> Pago
              </dt>
              <dd className="font-medium text-ink">
                {PAYMENT_METHOD_LABELS[order.paymentMethod]}
              </dd>
            </div>
            <div className="flex justify-between gap-3">
              <dt className="text-ink-muted">Código</dt>
              <dd className="font-mono text-xs font-semibold text-ink">
                {order.code}
              </dd>
            </div>
          </dl>
          <div className="mt-4 flex flex-wrap gap-2">
            <Link
              href={withTenant("/menu", tenantId)}
              className="btn-primary !px-4 !py-2 text-xs"
            >
              Pedir algo más
            </Link>
            <Link
              href={withTenant("/", tenantId)}
              className="rounded-full border border-line px-4 py-2 text-xs font-semibold text-ink-soft hover:bg-surface-muted"
            >
              <House size={14} aria-hidden /> Inicio
            </Link>
          </div>
        </section>
      </div>
    </div>
  );
}
