// For tools/sync_test.gd: forwards :8802 to the local test server (:8801) with delays: GETs answer after GET_MS, POST actions after POST_MS.
import http from "node:http";
const GET_MS = +process.env.GET_MS || 300, POST_MS = +process.env.POST_MS || 900;
http.createServer((req, res) => {
  const chunks = [];
  req.on("data", (c) => chunks.push(c));
  req.on("end", () => {
    const action = req.method === "POST" && /^\/rooms\/[^/]+\/(submit|prompt|react|favourite|rematch)$/.test(req.url);
    const fwd = () => {
      const p = http.request({ host: "127.0.0.1", port: 8801, path: req.url, method: req.method, headers: req.headers }, (r) => {
        const out = [];
        r.on("data", (c) => out.push(c));
        r.on("end", () => setTimeout(() => { res.writeHead(r.statusCode, r.headers); res.end(Buffer.concat(out)); }, req.method === "GET" ? GET_MS : 0));
      });
      p.end(Buffer.concat(chunks));
    };
    action ? setTimeout(fwd, POST_MS) : fwd();
  });
}).listen(8802, () => console.log("slow proxy on 8802"));
