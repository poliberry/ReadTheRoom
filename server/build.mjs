// Bundles the stand-in that passes requests on to game services (SERVER_ENTRY=src/index.ts builds the old game server)
// Bundles the game server into a single ESM file and zips it for Neon Functions.
//   node build.mjs           -> dist/index.mjs, dist/function.zip, dist/function.zip.b64
import { build } from "esbuild";
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync, rmSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const dist = join(here, "dist");
rmSync(dist, { recursive: true, force: true });
mkdirSync(dist);

await build({
  entryPoints: [join(here, process.env.SERVER_ENTRY || "src/forward.ts")],
  bundle: true,
  platform: "node",
  target: "node24",
  format: "esm",
  minify: true,
  external: ["ws", "pg-native"],
  banner: {
    js: "import{createRequire as ___cr}from'module';import{fileURLToPath as ___f}from'url';import{dirname as ___d}from'path';const require=___cr(import.meta.url);const __filename=___f(import.meta.url);const __dirname=___d(__filename);",
  },
  outfile: join(dist, "index.mjs"),
  logLevel: "info",
});

execFileSync("zip", ["-qj", join(dist, "function.zip"), join(dist, "index.mjs")]);
const b64 = readFileSync(join(dist, "function.zip")).toString("base64");
writeFileSync(join(dist, "function.zip.b64"), b64);
console.log(`function.zip: ${(b64.length / 1024).toFixed(0)} KiB base64`);
