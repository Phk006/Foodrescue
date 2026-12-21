import type { Config } from "tailwindcss";
export default { content: ["./app/**/*.{ts,tsx}", "./components/**/*.{ts,tsx}"], theme: { extend: { colors: { forest: "#174b3a", lime: "#d8ef80", cream: "#f7f7f1" } } }, plugins: [] } satisfies Config;
