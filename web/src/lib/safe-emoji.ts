export const DEFAULT_FOOD_EMOJI = "🍽️";

/** Returns a safe emoji for UI rendering; falls back when missing/corrupted. */
export function safeEmoji(value: unknown, fallback = DEFAULT_FOOD_EMOJI): string {
  if (typeof value !== "string") return fallback;
  const emoji = value.trim();
  if (!emoji) return fallback;
  // Broken encoding often surfaces as Unicode replacement chars.
  if (emoji.includes("\uFFFD")) return fallback;
  return emoji;
}
