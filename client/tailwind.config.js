/** @type {import('tailwindcss').Config} */
export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        ink: {
          900: "#0c0d0f",
          800: "#151619",
          700: "#181a1e",
          600: "#1e2025",
          500: "#25272c",
          400: "#30333a",
        },
        mist: {
          100: "#e7e9f3",
          300: "#b7bac1",
          400: "#a1a5ae",
        },
        gilt: "#e9c46a",
        ember: "#ff7a3d",
        aqua: "#a9c6ef",
        orchid: "#79b7ff",
        yuzu: "#f7d774",
        leaf: "#acd0e0",
      },
      fontFamily: {
        sans: ["Inter", "ui-sans-serif", "system-ui", "sans-serif"],
        mono: ["ui-monospace", "SFMono-Regular", "Menlo", "monospace"],
        display: ["Open Sans", "Inter", "ui-sans-serif", "system-ui", "sans-serif"],
      },
      keyframes: {
        aurora: {
          "0%,100%": { transform: "translate3d(0,0,0) rotate(0deg)", opacity: "0.18" },
          "33%": { transform: "translate3d(6%,-4%,0) rotate(8deg)", opacity: "0.26" },
          "66%": { transform: "translate3d(-5%,4%,0) rotate(-6deg)", opacity: "0.2" },
        },
        shimmer: {
          "0%": { backgroundPosition: "-200% 0" },
          "100%": { backgroundPosition: "200% 0" },
        },
        breathe: {
          "0%,100%": { transform: "scale(1)", opacity: "0.7" },
          "50%": { transform: "scale(1.04)", opacity: "1" },
        },
        floaty: {
          "0%,100%": { transform: "translateY(0)" },
          "50%": { transform: "translateY(-6px)" },
        },
        rise: {
          "0%": { opacity: "0", transform: "translateY(12px)" },
          "100%": { opacity: "1", transform: "translateY(0)" },
        },
      },
      animation: {
        aurora: "aurora 14s ease-in-out infinite",
        shimmer: "shimmer 2.6s linear infinite",
        breathe: "breathe 4.5s ease-in-out infinite",
        floaty: "floaty 6s ease-in-out infinite",
        rise: "rise 0.5s ease-out both",
      },
    },
  },
  plugins: [],
};
