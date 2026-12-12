// Read The Room's server now runs on Wildmouth game services.
// This stand-in keeps the old Neon address working for desktop builds that have it
// built in: every request is passed on, unchanged, to game services.
const TARGET = (process.env.GAME_SERVICES_RTR_URL || "https://api.wildmouth.games/read-the-room").replace(/\/$/, "");

const DROP_REQUEST = ["host", "connection", "content-length", "accept-encoding"];
const DROP_RESPONSE = ["content-encoding", "content-length", "transfer-encoding", "connection"];

export default {
  async fetch(req: Request): Promise<Response> {
    const url = new URL(req.url);
    const headers = new Headers(req.headers);
    for (const h of DROP_REQUEST) headers.delete(h);
    const hasBody = req.method !== "GET" && req.method !== "HEAD";
    try {
      const res = await fetch(TARGET + url.pathname + url.search, {
        method: req.method,
        headers,
        body: hasBody ? await req.arrayBuffer() : undefined,
        redirect: "manual",
      });
      const out = new Headers(res.headers);
      for (const h of DROP_RESPONSE) out.delete(h);
      return new Response(req.method === "HEAD" ? null : res.body, { status: res.status, headers: out });
    } catch (e) {
      console.error("forward failed", e);
      return new Response(JSON.stringify({ error: "The game server is unreachable right now. Try again in a moment." }), {
        status: 502,
        headers: { "content-type": "application/json", "access-control-allow-origin": "*" },
      });
    }
  },
};
