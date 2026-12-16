export const site = {
  name: "Restaurante Manía",
  tagline: "Digitaliza tu restaurante de principio a fin",
  description:
    "La herramienta integral para propietarios y gerentes de restaurantes. Conecta a tus clientes con tu equipo de manera fluida y sin errores de comunicación.",
  whatsappNumber: "573125866072",
  whatsappDisplay: "+57 312 586 6072",
  whatsappAdvisorMessage:
    "Hola, quiero asesoría sobre Restaurante Manía para mi restaurante.",
  whatsappStartMessage: "Hola, quiero empezar con Restaurante Manía.",
  // Pega aquí el ID o la URL de YouTube (ej: "dQw4w9WgXcQ" o "https://www.youtube.com/watch?v=...")
  youtubeVideoId: "SvyPlPamZTs",
};

export function whatsappUrl(message: string) {
  return `https://wa.me/${site.whatsappNumber}?text=${encodeURIComponent(message)}`;
}

export function advisorUrl() {
  return whatsappUrl(site.whatsappAdvisorMessage);
}

export function startUrl() {
  return whatsappUrl(site.whatsappStartMessage);
}

export function extractYoutubeId(value: string): string {
  const raw = value.trim();
  if (!raw) return "";
  if (/^[a-zA-Z0-9_-]{11}$/.test(raw)) return raw;
  try {
    const url = new URL(raw);
    if (url.hostname.includes("youtu.be")) return url.pathname.replace("/", "").slice(0, 11);
    const v = url.searchParams.get("v");
    if (v) return v.slice(0, 11);
    const parts = url.pathname.split("/");
    const embedIdx = parts.indexOf("embed");
    if (embedIdx >= 0 && parts[embedIdx + 1]) return parts[embedIdx + 1].slice(0, 11);
  } catch {
    return raw;
  }
  return raw;
}
