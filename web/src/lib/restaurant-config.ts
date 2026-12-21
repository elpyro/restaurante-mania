import { cache } from "react";
import { getDemoState } from "@/lib/demo-store";
import {
  DEFAULT_TENANT_ID,
  isDemoTenant,
  isTemplateTenant,
  registerTenantDefinition,
} from "@/lib/tenants";

export * from "./restaurant-config.shared";
import {
  DEFAULT_RESTAURANT_CONFIG,
  genericRestaurantConfig,
  isDynamicUsageError,
  normalizeConfig,
} from "./restaurant-config.shared";
import type { RestaurantConfig, RestaurantConfigSnapshot } from "./restaurant-config.shared";

export function saveDemoRestaurantConfig(
  tenantId: string,
  config: RestaurantConfig,
): void {
  if (!isDemoTenant(tenantId)) return;
  getDemoState(tenantId).config = config;
}

/**
 * Una única lectura compartida por layout, SEO y rutas públicas.
 * `getDocument` ya respeta revalidate=0; `cache` deduplica dentro de cada request.
 */
export const getRestaurantConfig = cache(
  async (tenantId = DEFAULT_TENANT_ID): Promise<RestaurantConfigSnapshot> => {
    const templateFallback = () => ({
      config: genericRestaurantConfig(tenantId),
      configured: false,
      source: "env" as const,
    });
    const { getDocument, isFirestoreConfigured, tenantPath } = await import("@/lib/firebase/rest");
    if (!isFirestoreConfigured()) {
      if (isTemplateTenant(tenantId)) return templateFallback();
      if (isDemoTenant(tenantId)) {
        return {
          config: getDemoState(tenantId).config,
          configured: false,
          source: "demo",
        };
      }
      return { config: DEFAULT_RESTAURANT_CONFIG, configured: false, source: "env" };
    }
    try {
      const doc = await getDocument<Record<string, unknown>>(
        tenantPath(tenantId, "restaurant"),
        "config",
        0,
      );
      if (!doc) {
        return isTemplateTenant(tenantId)
          ? templateFallback()
          : isDemoTenant(tenantId)
            ? { config: getDemoState(tenantId).config, configured: false, source: "demo" }
            : { config: DEFAULT_RESTAURANT_CONFIG, configured: false, source: "env" };
      }
      const config = normalizeConfig(
        doc as Record<string, unknown>,
        isTemplateTenant(tenantId) ? genericRestaurantConfig(tenantId) : DEFAULT_RESTAURANT_CONFIG,
      );
      registerTenantDefinition({
        id: tenantId,
        label: config.name,
        description: "",
        city: config.city,
        address: config.address,
        phone: config.phone,
        whatsapp: config.whatsapp,
        hours: config.hours,
        currency: config.currency,
      });
      return { config, configured: true, source: "firestore" };
    } catch (error) {
      if (!isDynamicUsageError(error)) {
        console.warn("[restaurant-config] Firestore no disponible, usando valores por defecto:", error);
      }
      return isTemplateTenant(tenantId)
        ? templateFallback()
        : isDemoTenant(tenantId)
          ? { config: getDemoState(tenantId).config, configured: false, source: "demo" }
          : { config: DEFAULT_RESTAURANT_CONFIG, configured: false, source: "env" };
    }
  },
);

