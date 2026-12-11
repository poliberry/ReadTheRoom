// A stand-in for the Neon Realtime proxy, for testing the Godot client's live connection
// (core/live_query.gd) against the local test server. It speaks protocol v3 as the
// @neon/realtime client expects: the seals are real (the local server issues them with
// TEST_SECRET), the query in each is run against the local Postgres every POLL_MS, and changed
// rows go out as keyed_results + commit. Every frame either way is checked against the official
// protocol schema, so a client message the real proxy would refuse fails here too.
//
//   node godot/tools/mock_realtime.mjs        (listens on :8810; the server's NEON_REALTIME_URL)
//
// FAULTS=drop      closes every connection after DROP_MS (the client must reconnect)
// FAULTS=suberror  fails each subscription once with subscription_error (it must resubscribe)
import { createRequire } from "node:module";
import { createHash, webcrypto } from "node:crypto";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "../..");
const require = createRequire(join(root, "server/node_modules/x.js"));
const { WebSocketServer } = require("ws");
const pg = require("pg");
const { decodeServerFrame, encodeClientMessage } = await import(join(root, "node_modules/@neon/realtime/dist/client/protocol/codec.js"));

export const TEST_SECRET = "nrt_live_1" + "A".repeat(43); // a throwaway key: 32 zero bytes
const PORT = +(process.env.PORT || 8810);
const POLL_MS = +(process.env.POLL_MS || 150);
const FAULTS = process.env.FAULTS || "";
const DROP_MS = +(process.env.DROP_MS || 6000);
const db = new pg.Pool({ connectionString: process.env.DATABASE_URL || "postgres://postgres@127.0.0.1:55432/rtr_new", types: { getTypeParser: () => (v) => v } });

const key = await webcrypto.subtle.importKey("raw", Buffer.from(TEST_SECRET.slice(10), "base64url"), { name: "AES-GCM" }, false, ["decrypt"]);
async function openSeal(capability) {
  const [h, , iv, ct, tag] = capability.split(".");
  const plain = await webcrypto.subtle.decrypt(
    { name: "AES-GCM", iv: Buffer.from(iv, "base64url"), additionalData: Buffer.from(h), tagLength: 128 },
    key,
    Buffer.concat([Buffer.from(ct, "base64url"), Buffer.from(tag, "base64url")]),
  );
  const claims = JSON.parse(Buffer.from(plain).toString());
  if (claims.exp * 1000 < Date.now()) throw Object.assign(new Error("expired"), { code: "authorization_expired" });
  return { sql: claims.sql, params: claims.parameters.map((p) => (p.value === null ? null : Buffer.from(p.value, "base64").toString())) };
}

let stats = { connections: 0, subscribes: 0, renews: 0, publications: 0, clientMessages: 0 };
const firstError = new Set();
let nextLive = 1n;

const wss = new WebSocketServer({ port: PORT, handleProtocols: (protocols) => (protocols.has("neon.realtime.v3") ? "neon.realtime.v3" : false) });
wss.on("connection", (ws) => {
  stats.connections++;
  const subs = new Map(); // live_id -> {query, rows: Map(rowKey -> text values), timer}
  let infoSeen = false;
  let txid = 1000n;
  const send = (m) => {
    const text = JSON.stringify(m);
    decodeServerFrame(text); // throws if the real client would reject it
    ws.send(text);
  };
  const fail = (why) => {
    console.log("PROTOCOL FAIL:", why);
    stats.protocolFailures = (stats.protocolFailures || 0) + 1;
    send({ type: "connection_error", code: "protocol_error", message: why });
    ws.close(1002, "protocol");
  };
  send({ type: "ready" });
  if (FAULTS.includes("drop")) setTimeout(() => ws.close(1011, "test drop"), DROP_MS);
  const ping = setInterval(() => send({ type: "ping", token: `s${Date.now()}` }), 4000);

  async function run(query) {
    const r = await db.query({ text: query.sql, values: query.params, rowMode: "array" });
    const rows = new Map();
    // our queries return one row per subscription: key it by the query's parameters
    r.rows.forEach((values, i) => rows.set(createHash("sha256").update(`${query.params.join("|")}#${i}`).digest("hex"), values));
    return { rows, fields: r.fields };
  }

  async function subscribe(m) {
    let query;
    try {
      query = await openSeal(m.authorization);
    } catch (e) {
      return send({ type: "subscribe_rejected", request_id: m.request_id, code: e.code || "authorization_failed", message: String(e.message) });
    }
    stats.subscribes++;
    const live = String(nextLive++);
    const epoch = "1";
    const first = await run(query);
    send({
      type: "subscribed", request_id: m.request_id, live_id: live, epoch, first_sequence: "1",
      columns: first.fields.map((f) => ({ name: f.name, type_oid: f.dataTypeID, typmod: -1, codec: "pg_text" })),
    });
    send({ type: "baseline_sync_start", live_id: live, epoch, baseline_sync_attempt: "1", scope: { kind: "all" }, mvcc: { xmin: "1", xmax: "1", xip: [] } });
    const rows = [...first.rows].map(([row_key, values]) => ({ row_key, values }));
    if (rows.length) send({ type: "baseline_sync_batch", live_id: live, epoch, baseline_sync_attempt: "1", index: 0, rows });
    send({ type: "baseline_sync_end", live_id: live, epoch, baseline_sync_attempt: "1", batch_count: rows.length ? 1 : 0 });
    const sub = { query, rows: first.rows, next: 1n }; // each live ID's ticks count from first_sequence
    subs.set(live, sub);
    if (FAULTS.includes("suberror") && !firstError.has(m.authorization.slice(-20))) {
      firstError.add(m.authorization.slice(-20));
      setTimeout(() => {
        subs.delete(live);
        send({ type: "subscription_error", live_id: live, code: "upstream_cancelled", message: "test fault" });
      }, 2500);
    }
    sub.timer = setInterval(async () => {
      if (!subs.has(live)) return clearInterval(sub.timer);
      let now;
      try {
        now = await run(sub.query);
      } catch {
        return;
      }
      if (!subs.has(live)) return;
      const changes = [];
      for (const [k, v] of now.rows) if (JSON.stringify(sub.rows.get(k)) !== JSON.stringify(v)) changes.push({ op: "upsert", row_key: k, values: v });
      for (const k of sub.rows.keys()) if (!now.rows.has(k)) changes.push({ op: "remove", row_key: k });
      sub.rows = now.rows;
      if (!changes.length) return;
      const pid = `p${++stats.publications}`;
      const sequence = sub.next++;
      txid += 1n;
      send({ type: "open", publication_id: pid });
      send({ type: "keyed_results", publication_id: pid, index: 0, txids: [String(txid)], targets: [{ live_id: live, epoch, sequence: String(sequence) }], changes });
      send({ type: "commit", publication_id: pid, body_count: 1, frontier: { lsn: `0/${(Number(txid) * 64).toString(16).toUpperCase()}` } });
      send({ type: "progress", mvcc: { xmin: String(txid + 1n), xmax: String(txid + 1n), xip: [] } });
    }, POLL_MS);
  }

  ws.on("message", async (data, isBinary) => {
    if (isBinary) return fail("binary frame");
    let m;
    try {
      m = JSON.parse(String(data));
      encodeClientMessage(m); // the official schema check
    } catch (e) {
      return fail(`bad client message ${String(data).slice(0, 200)}: ${e.message}`);
    }
    stats.clientMessages++;
    if (m.type === "client_info") {
      if (infoSeen) return fail("client_info twice");
      infoSeen = true;
      return console.log("client_info", m.metadata);
    }
    if (m.type === "ping") return send({ type: "pong", token: m.token });
    if (m.type === "pong") return;
    if (!infoSeen) return fail(`${m.type} before client_info`);
    if (m.type === "subscribe") return subscribe(m);
    if (m.type === "renew") {
      try {
        const q = await openSeal(m.authorization);
        if (subs.has(m.live_id)) subs.get(m.live_id).query = q;
        stats.renews++;
        return send({ type: "renewed", live_id: m.live_id });
      } catch {
        return send({ type: "subscription_error", live_id: m.live_id, code: "renewal_failed", message: "bad seal" });
      }
    }
    if (m.type === "unsubscribe") {
      subs.delete(m.live_id);
      return send({ type: "unsubscribed", live_id: m.live_id });
    }
  });
  ws.on("close", () => {
    clearInterval(ping);
    for (const s of subs.values()) clearInterval(s.timer);
    subs.clear();
  });
});
setInterval(() => console.log("STATS", JSON.stringify(stats)), 5000);
console.log("mock realtime on", PORT, FAULTS ? `faults: ${FAULTS}` : "");
