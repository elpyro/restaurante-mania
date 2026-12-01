/** Segundos de caché para respuestas públicas del catálogo/config.
 *  Rollback rápido: poner 0 y/o volver a `dynamic = "force-dynamic"` en las rutas. */
export const PUBLIC_REVALIDATE_SECONDS = 60;

export const PUBLIC_CACHE_HEADERS = {
  "Cache-Control": "public, s-maxage=60, stale-while-revalidate=120",
} as const;
