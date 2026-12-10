// Writes godot.json for a Godot ("vX.Y.Z-stable") release: one entry per platform with the build's
// download URL, size, SHA-256 and (when updater signing is set up) its minisign signature.
// The Godot app's updater (godot/core/updater.gd) reads it, and so does the old Tauri app's one-time
// move to this app (src-tauri/src/migrate.rs), which also checks the signature.
// Env: DIST (folder with the builds), VERSION, TAG, REPO (owner/name).
import { createHash } from "node:crypto";
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const { DIST, VERSION, TAG, REPO } = process.env;

// File name -> updater platform key (godot/core/updater.gd's platform_key()).
const RULES = [
  [/-windows-x86_64\.exe$/, "windows-x86_64"],
  [/-macos-universal\.zip$/, "macos-universal"],
  [/-linux\.x86_64$/, "linux-x86_64"],
  [/-linux-x86_64\.AppImage$/, "linux-x86_64-appimage"],
];

const platforms = {};
for (const name of readdirSync(DIST)) {
  const rule = RULES.find(([re]) => re.test(name));
  if (!rule) continue;
  const path = join(DIST, name);
  const sigPath = `${path}.sig`;
  platforms[rule[1]] = {
    name,
    url: `https://github.com/${REPO}/releases/download/${TAG}/${encodeURIComponent(name)}`,
    size: statSync(path).size,
    sha256: createHash("sha256").update(readFileSync(path)).digest("hex"),
    ...(existsSync(sigPath) ? { signature: readFileSync(sigPath, "utf8").trim() } : {}),
  };
}

const missing = RULES.map(([, key]) => key).filter((key) => !platforms[key]);
if (missing.length) {
  console.error(`Missing builds for: ${missing.join(", ")}`);
  process.exit(1);
}

const manifest = { version: VERSION, tag: TAG, pub_date: new Date().toISOString(), platforms };
writeFileSync(join(DIST, "godot.json"), JSON.stringify(manifest, null, 2));
console.log(`godot.json for ${TAG}: ${Object.keys(platforms).join(", ")}`);
