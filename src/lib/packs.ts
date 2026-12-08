import index from "virtual:pack-index";
import type { PackData, PackSummary } from "../../shared/types";
import { api } from "./api";

// Card data for the official packs is split out of the main bundle and loaded on demand.
const files = import.meta.glob<PackData>("../../shared/packs/*.json", { import: "default" });
const loader = (id: string) => files[`../../shared/packs/${id}.json`];

/** Official packs that ship with the game (summaries only; see loadPacks for the cards). */
export const BUNDLED: PackSummary[] = index.map((p) => ({
  ...p,
  ownerId: null,
  ownerName: "Read The Room",
  isPublic: true,
  isOfficial: true,
  playCount: 0,
  updatedAt: "",
}));

export const isBundled = (id: string) => index.some((p) => p.id === id);
export const isNsfw = (p: Pick<PackSummary, "id"> & { nsfw?: boolean }) => !!p.nsfw || !!index.find((x) => x.id === p.id)?.nsfw;

const remoteCache = new Map<string, PackData>();

/** Load full pack data for a game: bundled packs locally, community packs from the API. */
export async function loadPacks(ids: string[]): Promise<PackData[]> {
  const out: PackData[] = [];
  for (const id of ids) {
    if (isBundled(id) && loader(id)) {
      out.push(await loader(id)());
      continue;
    }
    let remote = remoteCache.get(id);
    if (!remote) {
      remote = await api.getPack(id);
      remoteCache.set(id, remote);
    }
    out.push(remote);
  }
  return out;
}

/**
 * Parse pack JSON in either our format or the widely used community format
 * ({ black: [{text, pick}], white: [string | {text}] }), or plain text.
 */
export function parsePackImport(raw: string): { prompts: { text: string; pick: number }[]; responses: string[]; name?: string; description?: string } {
  const trimmed = raw.trim();
  if (trimmed.startsWith("{") || trimmed.startsWith("[")) {
    const json = JSON.parse(trimmed);
    const packs = Array.isArray(json) ? json : [json];
    const prompts: { text: string; pick: number }[] = [];
    const responses: string[] = [];
    let name: string | undefined;
    let description: string | undefined;
    for (const p of packs) {
      name ??= p.name;
      description ??= p.description;
      const black = p.prompts ?? p.black ?? p.blackCards ?? [];
      const white = p.responses ?? p.white ?? p.whiteCards ?? [];
      for (const b of black) {
        const text = normalizePrompt(typeof b === "string" ? b : String(b.text ?? ""));
        if (text) prompts.push({ text, pick: Number(b.pick) || Math.max(1, (text.match(/_/g) ?? []).length) });
      }
      for (const w of white) {
        const text = (typeof w === "string" ? w : String(w.text ?? "")).trim();
        if (text) responses.push(text);
      }
    }
    return { prompts, responses, name, description };
  }
  // plain text: lines containing "_" or ending with "?" are prompts
  const prompts: { text: string; pick: number }[] = [];
  const responses: string[] = [];
  for (const line of trimmed.split(/\r?\n/)) {
    const t = line.trim();
    if (!t) continue;
    if (t.includes("_") || t.endsWith("?")) prompts.push({ text: normalizePrompt(t), pick: Math.max(1, (t.match(/_+/g) ?? []).length) });
    else responses.push(t);
  }
  return { prompts, responses };
}

function normalizePrompt(t: string) {
  return t.trim().replace(/_{2,}/g, "_");
}
