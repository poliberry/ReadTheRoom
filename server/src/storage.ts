// Sound pack files live in a public-read Neon Object Storage bucket (S3-compatible). Uploads go there
// directly with short-lived signed links; the server never handles the audio.
//
// Credentials come from the environment, or from private.settings.
// Requests are signed with AWS Signature V4 (query-string form), written out here to avoid the AWS SDK.
import { createHash, createHmac } from "node:crypto";
import { pool } from "./db";

const ENDPOINT = (process.env.SOUNDS_S3_ENDPOINT || "https://br-dry-rain-be5eamp4.storage.c-9.us-east-2.aws.neon.tech").replace(/\/$/, "");
const REGION = process.env.SOUNDS_S3_REGION || "us-east-2";
export const BUCKET = process.env.SOUNDS_BUCKET || "sounds";

export interface StorageKeys {
  id: string;
  secret: string;
}

const KEY_TTL_MS = 60_000;
let cached: { value: StorageKeys | null; at: number } = { value: null, at: 0 };
export async function storageKeys(): Promise<StorageKeys | null> {
  const envId = process.env.STORAGE_ACCESS_KEY_ID?.trim();
  const envSecret = process.env.STORAGE_SECRET_ACCESS_KEY?.trim();
  if (envId && envSecret) return { id: envId, secret: envSecret };
  if (Date.now() - cached.at < KEY_TTL_MS) return cached.value;
  try {
    const { rows } = await pool.query("SELECT name, value FROM private.settings WHERE name IN ('STORAGE_ACCESS_KEY_ID', 'STORAGE_SECRET_ACCESS_KEY')");
    const get = (n: string) => (rows.find((r) => r.name === n)?.value as string | undefined)?.trim();
    const id = get("STORAGE_ACCESS_KEY_ID");
    const secret = get("STORAGE_SECRET_ACCESS_KEY");
    cached = { value: id && secret ? { id, secret } : null, at: Date.now() };
  } catch {
    cached = { value: null, at: Date.now() }; // table missing: same as no key
  }
  return cached.value;
}

export const uploadsEnabled = async () => !!(await storageKeys());

export const publicUrl = (key: string) => `${ENDPOINT}/${BUCKET}/${encodePath(key)}`;

// RFC 3986 encoding as SigV4 wants it: only A-Z a-z 0-9 - . _ ~ stay as they are
const enc = (s: string) => encodeURIComponent(s).replace(/[!'()*]/g, (c) => "%" + c.charCodeAt(0).toString(16).toUpperCase());
const encodePath = (key: string) => key.split("/").map(enc).join("/");
const sha256 = (s: string) => createHash("sha256").update(s, "utf8").digest("hex");
const hmac = (k: Buffer | string, s: string) => createHmac("sha256", k).update(s, "utf8").digest();

/** A presigned URL for one request; `headers` (lower-case) must be sent exactly as given, as they are signed. */
export function presign(
  keys: StorageKeys,
  method: "GET" | "PUT" | "HEAD" | "DELETE",
  key: string,
  opts: { expires?: number; headers?: Record<string, string>; now?: Date } = {},
) {
  const url = new URL(`${ENDPOINT}/${BUCKET}/${encodePath(key)}`);
  const now = opts.now ?? new Date();
  const amzDate = now.toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, ""); // 20261209T050541Z
  const day = amzDate.slice(0, 8);
  const scope = `${day}/${REGION}/s3/aws4_request`;
  const headers: Record<string, string> = { host: url.host, ...(opts.headers ?? {}) };
  const names = Object.keys(headers)
    .map((h) => h.toLowerCase())
    .sort();
  const signedHeaders = names.join(";");
  const query: Record<string, string> = {
    "X-Amz-Algorithm": "AWS4-HMAC-SHA256",
    "X-Amz-Credential": `${keys.id}/${scope}`,
    "X-Amz-Date": amzDate,
    "X-Amz-Expires": String(opts.expires ?? 300),
    "X-Amz-SignedHeaders": signedHeaders,
  };
  const canonicalQuery = Object.keys(query)
    .sort()
    .map((k) => `${enc(k)}=${enc(query[k])}`)
    .join("&");
  const lower = Object.fromEntries(Object.entries(headers).map(([k, v]) => [k.toLowerCase(), v.trim().replace(/\s+/g, " ")]));
  const canonicalHeaders = names.map((h) => `${h}:${lower[h]}\n`).join("");
  const canonicalRequest = [method, url.pathname, canonicalQuery, canonicalHeaders, signedHeaders, "UNSIGNED-PAYLOAD"].join("\n");
  const toSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256(canonicalRequest)].join("\n");
  const kDate = hmac(`AWS4${keys.secret}`, day);
  const kSigning = hmac(hmac(hmac(kDate, REGION), "s3"), "aws4_request");
  const signature = createHmac("sha256", kSigning).update(toSign, "utf8").digest("hex");
  const sent = { ...(opts.headers ?? {}) };
  return { url: `${url.origin}${url.pathname}?${canonicalQuery}&X-Amz-Signature=${signature}`, method, headers: sent };
}

/** Size and type of a stored object, or null when it isn't there. */
export async function headObject(key: string): Promise<{ bytes: number; type: string } | null> {
  const keys = await storageKeys();
  if (!keys) return null;
  const p = presign(keys, "HEAD", key, { expires: 60 });
  const res = await fetch(p.url, { method: "HEAD", signal: AbortSignal.timeout(10_000) });
  if (res.status === 404 || res.status === 403) return null;
  if (!res.ok) throw new Error(`storage HEAD ${res.status}`);
  return { bytes: Number(res.headers.get("content-length") ?? 0), type: res.headers.get("content-type") ?? "" };
}

/** Best effort: a leftover file costs a little storage, nothing more. */
export async function deleteObject(key: string) {
  const keys = await storageKeys();
  if (!keys) return;
  try {
    const p = presign(keys, "DELETE", key, { expires: 60 });
    const res = await fetch(p.url, { method: "DELETE", signal: AbortSignal.timeout(10_000) });
    if (!res.ok && res.status !== 404) console.error("storage DELETE", res.status);
  } catch (e) {
    console.error("storage DELETE failed", String(e).slice(0, 120));
  }
}
