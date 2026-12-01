import { Lock, MessageCircle } from "lucide-react";
import { whatsappUrl } from "@/lib/site";

export function BillingBlockedBanner({
  tenantName,
  whatsapp,
}: {
  tenantName: string;
  whatsapp?: string;
}) {
  const href = whatsappUrl(
    "Hola, quiero activar la suscripción de mi restaurante para seguir usando el servicio.",
    whatsapp,
    tenantName,
  );

  return (
    <div className="mx-auto max-w-6xl px-4 pt-6 sm:px-6">
      <div className="rounded-2xl border border-red-200 bg-red-50 p-5 text-red-900 shadow-sm">
        <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
          <div className="flex items-start gap-3">
            <div className="mt-0.5 rounded-full bg-red-100 p-2 text-red-700">
              <Lock size={18} aria-hidden />
            </div>
            <div>
              <p className="text-sm font-semibold uppercase tracking-wide text-red-700">
                Servicio bloqueado
              </p>
              <h2 className="mt-1 text-lg font-bold">
                La membresía de {tenantName} está vencida o bloqueada
              </h2>
              <p className="mt-1 text-sm text-red-800">
                Activa tu suscripción para seguir disfrutando del servicio y recibir pedidos en línea.
              </p>
            </div>
          </div>
          <a
            href={href}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center justify-center gap-2 rounded-xl bg-red-700 px-4 py-2.5 text-sm font-semibold text-white transition hover:bg-red-800"
          >
            <MessageCircle size={16} aria-hidden />
            Activar suscripción
          </a>
        </div>
      </div>
    </div>
  );
}
