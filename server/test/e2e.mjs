// End-to-end test against a deployed server: auth proxy, rooms, a few rounds with a bot,
// and a Neon Realtime live-query subscription.
//   API_URL=https://... node test/e2e.mjs
import WebSocket from "ws";
import { HttpsProxyAgent } from "https-proxy-agent";
import { createRealtimeClient } from "@neon/realtime/client";

const API = (process.env.API_URL ?? "https://br-dry-rain-be5eamp4-api.compute.c-9.us-east-2.aws.neon.tech").replace(/\/$/, "");
const proxy = process.env.HTTPS_PROXY || process.env.https_proxy;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const assert = (cond, msg) => {
  if (!cond) throw new Error("ASSERT: " + msg);
};

async function call(path, { method = "GET", body, jwt } = {}) {
  const res = await fetch(API + path, {
    method,
    headers: { ...(body ? { "content-type": "application/json" } : {}), ...(jwt ? { authorization: `Bearer ${jwt}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(`${method} ${path} -> ${res.status} ${JSON.stringify(data)}`);
  return data;
}

async function user(n) {
  const email = `rtr.e2e.${n}@example.com`;
  const password = "correct-horse-42";
  try {
    return await call("/auth/sign-in", { method: "POST", body: { email, password } });
  } catch {
    return call("/auth/sign-up", { method: "POST", body: { email, password, name: `E2E ${n}` } });
  }
}

const t0 = Date.now();
const [a, b, c] = await Promise.all([user(1), user(2), user(3)]);
console.log("signed in", a.user.name, b.user.name, c.user.name, `${Date.now() - t0}ms`);

// token refresh round-trip
const refreshed = await call("/auth/token", { method: "POST", body: { session: a.session } });
assert(refreshed.jwt && refreshed.user.id === a.user.id, "refresh returns jwt");
const me = await call("/me", { jwt: a.jwt });
console.log("me:", me.name, me.gamesPlayed, "games");

let snap = await call("/rooms", { method: "POST", jwt: a.jwt, body: { isPublic: false, settings: { packIds: ["base"], pointsToWin: 2, submitSeconds: 0, judgeSeconds: 0, revealSeconds: 2 } } });
const roomId = snap.room.id;
console.log("room", snap.room.code, roomId);
await call("/rooms/join", { method: "POST", jwt: b.jwt, body: { code: snap.room.code } });
await call("/rooms/join", { method: "POST", jwt: c.jwt, body: { code: snap.room.code.toLowerCase() } });
snap = await call(`/rooms/${roomId}/bot`, { method: "POST", jwt: a.jwt });
assert(snap.view.players.length === 4, "4 players");

// realtime subscription for user b
const { sealed } = await call(`/rooms/${roomId}/live`, { method: "POST", jwt: b.jwt });
assert(sealed?.capability, "sealed query");
const { realtimeUrl } = await call("/config");
const rt = createRealtimeClient({
  url: realtimeUrl,
  webSocketFactory: (url, protocols) => new WebSocket(url, protocols, proxy ? { agent: new HttpsProxyAgent(proxy) } : {}),
});
const sub = rt.subscribe(sealed);
let liveVersion = 0;
let liveStatus = "";
sub.onChange((s) => {
  liveStatus = s.status;
  if (s.status === "error") console.log("realtime error", s.error);
  const row = s.data?.[0];
  if (row) liveVersion = Number(row.version);
});

snap = await call(`/rooms/${roomId}/start`, { method: "POST", jwt: a.jwt });
assert(snap.view.phase === "submitting", "submitting after start");
assert(snap.hand.length === 10, "dealt 10 cards");
const startVersion = snap.view.version;

const users = { [a.user.id]: a, [b.user.id]: b, [c.user.id]: c };
for (let round = 0; round < 20; round++) {
  let s = await call(`/rooms/${roomId}`, { jwt: a.jwt });
  if (s.view.phase === "gameOver") break;
  const view = s.view;
  const pick = view.prompt.pick;
  console.log(`round ${view.round}: "${view.prompt.text}" (pick ${pick}) judge=${view.players.find((p) => p.id === view.czarId).name}`);
  for (const u of [a, b, c]) {
    if (u.user.id === view.czarId) continue;
    const mine = await call(`/rooms/${roomId}`, { jwt: u.jwt });
    if (mine.view.phase !== "submitting" || mine.submitted.length) continue;
    await call(`/rooms/${roomId}/submit`, { method: "POST", jwt: u.jwt, body: { cardIds: mine.hand.slice(0, pick).map((x) => x.id) } });
  }
  // wait for the bot to play (ticks), then judge
  for (let i = 0; i < 30; i++) {
    s = await call(`/rooms/${roomId}/tick`, { method: "POST", jwt: a.jwt });
    if (s.view.phase !== "submitting") break;
    await sleep(700);
  }
  if (s.view.phase === "judging") {
    assert(s.view.submissions.every((x) => x.cards && x.playerId === null), "anonymous submissions with cards");
    const czar = users[s.view.czarId];
    if (czar) s = await call(`/rooms/${roomId}/judge`, { method: "POST", jwt: czar.jwt, body: { index: 0 } });
    for (let i = 0; i < 30 && s.view.phase === "judging"; i++) {
      await sleep(700);
      s = await call(`/rooms/${roomId}/tick`, { method: "POST", jwt: a.jwt });
    }
  }
  assert(s.view.phase === "reveal" || s.view.phase === "gameOver", `reveal, got ${s.view.phase}`);
  const w = s.view.players.find((p) => p.id === s.view.roundWinnerId);
  console.log(`  winner: ${w.name} — ${s.view.submissions[s.view.winningIndex].cards.map((x) => x.text).join(" / ")}`);
  for (let i = 0; i < 20 && s.view.phase === "reveal"; i++) {
    await sleep(600);
    s = await call(`/rooms/${roomId}/tick`, { method: "POST", jwt: a.jwt });
  }
}
const final = await call(`/rooms/${roomId}`, { jwt: a.jwt });
console.log("final phase", final.view.phase, "winner", final.view.players.find((p) => p.id === final.view.gameWinnerId)?.name);
assert(final.view.phase === "gameOver", "game over");

await sleep(1500);
console.log(`realtime: status=${liveStatus} liveVersion=${liveVersion} start=${startVersion} final=${final.view.version}`);
assert(liveVersion >= final.view.version - 1, "realtime delivered recent versions");
sub.unsubscribe();
rt.close();

// security: a non-member can't read the room
const d = await user(4);
let blocked = false;
try {
  await call(`/rooms/${roomId}`, { jwt: d.jwt });
} catch {
  blocked = true;
}
assert(blocked, "non-member blocked");

for (const u of [a, b, c]) await call(`/rooms/${roomId}/leave`, { method: "POST", jwt: u.jwt });
console.log(`E2E OK in ${((Date.now() - t0) / 1000).toFixed(1)}s`);
process.exit(0);
