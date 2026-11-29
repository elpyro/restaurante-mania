/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: true,
  poweredByHeader: false,
  images: {
    remotePatterns: [
      { protocol: "https", hostname: "firebasestorage.googleapis.com" },
      { protocol: "https", hostname: "firebasestorage.app" },
      { protocol: "https", hostname: "images.unsplash.com" },
    ],
    // El optimizador sirve AVIF/WebP y guarda el resultado en disco; con un
    // TTL largo, las visitas posteriores no vuelven a descargar la imagen
    // original (que está en Firebase Storage).
    formats: ["image/avif", "image/webp"],
    minimumCacheTTL: 60 * 60 * 24 * 30,
  },
};

export default nextConfig;
