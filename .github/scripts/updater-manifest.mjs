// Builds latest.json for the Tauri updater from the installers and .sig files on a release,
// then uploads it to that release. Run once, after every platform has finished uploading.
// Env: GITHUB_TOKEN, REPO (owner/name), RELEASE_ID, VERSION.
import { writeFileSync } from "node:fs";

const { GITHUB_TOKEN, REPO, RELEASE_ID, VERSION } = process.env;
const gh = async (url, init = {}) => {
  const res = await fetch(url.startsWith("https://") ? url : `https://api.github.com/repos/${REPO}${url}`, {
    ...init,
    headers: { authorization: `Bearer ${GITHUB_TOKEN}`, accept: "application/vnd.github+json", ...init.headers },
  });
  if (!res.ok && res.status !== 404) throw new Error(`${init.method ?? "GET"} ${url}: ${res.status} ${await res.text()}`);
  return res;
};

// Installer file -> updater platform keys. The first matching key per platform is what the
// updater asks for ({os}-{arch}-{installer}); the plain {os}-{arch} key is its fallback.
const RULES = [
  [/\.AppImage$/, ["linux-x86_64-appimage", "linux-x86_64"]],
  [/_amd64\.deb$/, ["linux-x86_64-deb"]],
  [/aarch64\.app\.tar\.gz$/, ["darwin-aarch64-app", "darwin-aarch64"]],
  [/x64\.app\.tar\.gz$/, ["darwin-x86_64-app", "darwin-x86_64"]],
  [/-setup\.exe$/, ["windows-x86_64-nsis", "windows-x86_64"]],
  [/\.msi$/, ["windows-x86_64-msi"]],
];

const release = await (await gh(`/releases/${RELEASE_ID}`)).json();
const assets = release.assets;
const platforms = {};
for (const asset of assets) {
  const sig = assets.find((a) => a.name === `${asset.name}.sig`);
  const rule = RULES.find(([re]) => re.test(asset.name));
  if (!sig || !rule) continue;
  const signature = (await (await gh(`/releases/assets/${sig.id}`, { headers: { accept: "application/octet-stream" } })).text()).trim();
  const url = `https://github.com/${REPO}/releases/download/${release.tag_name}/${encodeURIComponent(asset.name)}`;
  for (const key of rule[1]) platforms[key] ??= { signature, url };
}

if (!Object.keys(platforms).length) {
  console.log("No signed installers on this release (updater signing not configured), skipping latest.json.");
  process.exit(0);
}

const manifest = { version: VERSION, notes: release.body ?? "", pub_date: new Date().toISOString(), platforms };
writeFileSync("latest.json", JSON.stringify(manifest, null, 2));
console.log(`latest.json for ${VERSION}: ${Object.keys(platforms).join(", ")}`);

const old = assets.find((a) => a.name === "latest.json");
if (old) await gh(`/releases/assets/${old.id}`, { method: "DELETE" });
await gh(`https://uploads.github.com/repos/${REPO}/releases/${RELEASE_ID}/assets?name=latest.json`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify(manifest, null, 2),
});
