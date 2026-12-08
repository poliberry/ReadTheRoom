// Uploads the bundled server (dist/index.mjs) to the Neon Function loader.
//   API_URL=https://...  DEPLOY_TOKEN=...  node deploy.mjs
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const url = (process.env.API_URL || "https://br-dry-rain-be5eamp4-api.compute.c-9.us-east-2.aws.neon.tech").replace(/\/$/, "");
const token = process.env.DEPLOY_TOKEN;
if (!token) {
  console.error("DEPLOY_TOKEN is not set");
  process.exit(1);
}
const code = readFileSync(join(here, "dist/index.mjs"), "utf8");
const res = await fetch(`${url}/__deploy`, {
  method: "POST",
  headers: { authorization: `Bearer ${token}`, "content-type": "text/javascript" },
  body: code,
});
const text = await res.text();
console.log(res.status, text);
if (!res.ok) process.exit(1);
