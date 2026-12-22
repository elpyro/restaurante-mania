import type { Metadata } from "next";
import { CartView } from "@/components/CartView";
import { getRestaurantConfig } from "@/lib/restaurant-config";
import { getServerTenantId } from "@/lib/tenant-server";

export const metadata: Metadata = {
  title: "Tu carrito",
  description: "Revisa los productos de tu pedido antes de confirmar.",
  robots: { index: false, follow: false },
};

export default async function CartPage() {
  const tenantId = await getServerTenantId();
  const { config } = await getRestaurantConfig(tenantId);

  return (
    <div className="mx-auto max-w-6xl px-4 py-10 sm:px-6 sm:py-14">
      <header className="mb-8 animate-fade-up">
        <h1 className="section-title mt-4">Tu carrito</h1>
        {config.cartSubtitle.trim() ? (
          <p className="mt-2 text-sm text-ink-muted">{config.cartSubtitle}</p>
        ) : null}
      </header>
      <CartView cartNote={config.cartNote} />
    </div>
  );
}
