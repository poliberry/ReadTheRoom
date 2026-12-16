import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
// @ts-expect-error type error without @types/node package
import process from "node:process";
// @ts-expect-error type error without @types/node package
import { readFileSync } from "node:fs";
const host = process.env.TAURI_DEV_HOST;
const appVersion: string = JSON.parse(readFileSync(new URL("./src-tauri/tauri.conf.json", import.meta.url), "utf8")).version;

// Official packs ship with the game but load when a game starts; the menus get a small index built from the files.
const OFFICIAL_PACKS = ["base", "office", "afterdark", "hangover"];
function packIndex() {
  const id = "virtual:pack-index";
  return {
    name: "pack-index",
    resolveId: (s: string) => (s === id ? "\0" + id : null),
    load(s: string) {
      if (s !== "\0" + id) return null;
      const out = [];
      for (const name of OFFICIAL_PACKS) {
        const file = new URL(`./shared/packs/${name}.json`, import.meta.url);
        let p;
        try {
          p = JSON.parse(readFileSync(file, "utf8"));
        } catch {
          continue;
        }
        // @ts-expect-error vite plugin context
        this.addWatchFile?.(file.pathname);
        out.push({ id: p.id, name: p.name, description: p.description, nsfw: !!p.nsfw, promptCount: p.prompts.length, responseCount: p.responses.length });
      }
      return `export default ${JSON.stringify(out)};`;
    },
  };
}

// https://vite.dev/config/
export default defineConfig(() => ({
  // Relative asset paths by default (the desktop app loads from its own scheme); the Pages build passes WEB_BASE.
  base: process.env.WEB_BASE || "./",
  build: {
    chunkSizeWarningLimit: 1200,
    rollupOptions: {
      output: {
        // Long-lived vendor chunks: an app update doesn't make players re-download three.js.
        manualChunks(id: string) {
          if (/node_modules[\\/](three|@react-three)[\\/]/.test(id)) return "three";
          if (/node_modules[\\/](react|react-dom|scheduler|zustand)[\\/]/.test(id)) return "react";
        },
      },
    },
  },
  define: { __APP_VERSION__: JSON.stringify(appVersion) },
  plugins: [react(), packIndex()],

  // Tauri dev: do not obscure rust errors, fixed port, ignore src-tauri
  clearScreen: false,
  server: {
    port: 1420,
    strictPort: true,
    host: host || false,
    hmr: host
      ? {
          protocol: "ws",
          host,
          port: 1421,
        }
      : undefined,
    watch: {
      ignored: ["**/src-tauri/**"],
    },
  },
}));
