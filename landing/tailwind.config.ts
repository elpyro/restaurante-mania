import type { Config } from "tailwindcss";

export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      fontFamily: {
        sans: ["Plus Jakarta Sans", "Inter", "system-ui", "sans-serif"],
        display: ["Lora", "Merriweather", "Georgia", "serif"],
      },
      colors: {
        brand: {
          50: "#fdf3f0",
          100: "#fbe7e1",
          200: "#f5cfc3",
          300: "#eeab96",
          400: "#ee7a5a",
          500: "#E85D35",
          600: "#d94f2a",
          700: "#C94A26",
          800: "#a33a1f",
          900: "#7a2d19",
        },
        ink: {
          950: "#141211",
          900: "#221F1D",
          800: "#2d2927",
          700: "#36312E",
          600: "#4a4542",
          400: "#B8B3B0",
        },
        mint: {
          50: "#faf7f6",
          100: "#f2eeec",
          200: "#e3ddda",
          300: "#cfc6c1",
          400: "#B8B3B0",
          500: "#8f8884",
          600: "#6f6966",
          700: "#4f4a48",
        },
      },
      boxShadow: {
        glow: "0 0 0 1px rgba(232,93,53,.22), 0 20px 60px -20px rgba(232,93,53,.35)",
        soft: "0 24px 80px -30px rgba(20,18,17,.55)",
      },
      backgroundImage: {
        "hero-mesh":
          "radial-gradient(ellipse 70% 50% at 80% 0%, rgba(232,93,53,.18), transparent 60%), radial-gradient(ellipse 50% 40% at 10% 80%, rgba(232,93,53,.08), transparent 60%)",
      },
      keyframes: {
        float: {
          "0%,100%": { transform: "translateY(0px)" },
          "50%": { transform: "translateY(-14px)" },
        },
        "pulse-glow": {
          "0%,100%": { boxShadow: "0 0 0 0 rgba(232,93,53,.45)" },
          "50%": { boxShadow: "0 0 0 14px rgba(232,93,53,0)" },
        },
      },
      animation: {
        float: "float 6s ease-in-out infinite",
        "float-delayed": "float 7s ease-in-out 1s infinite",
        "pulse-glow": "pulse-glow 2.2s ease-in-out infinite",
      },
    },
  },
  plugins: [],
} satisfies Config;
