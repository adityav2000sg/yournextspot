// Where a test server keeps photos, in place of Cloudflare R2: enough of the same interface for the app to send a photo and
// for a friend to open it. Private like the real one: a link without its signature, or an old one, opens nothing. In memory only.
//   node scripts/photo-store-stub.mjs [port]
import http from "node:http";
const kept = new Map(), xml = (s) => `<?xml version="1.0" encoding="UTF-8"?>${s}`;
http.createServer((req, res) => {
  const url = new URL(req.url, "http://localhost"), key = decodeURIComponent(url.pathname.split("/").slice(2).join("/"));
  const body = []; req.on("data", (d) => body.push(d)); req.on("end", () => {
    const say = (code, text = "", type = "application/xml") => { res.writeHead(code, { "Content-Type": type, "Content-Length": Buffer.byteLength(text) }); res.end(req.method === "HEAD" ? undefined : text); };
    if (url.pathname === "/up") return say(200, "ok", "text/plain");
    const q = url.searchParams, d = q.get("X-Amz-Date");
    const at = d ? Date.parse(d.replace(/(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)(\d\d)Z/, "$1-$2-$3T$4:$5:$6Z")) : NaN;
    if (!req.headers.authorization && !(q.get("X-Amz-Signature") && at + Number(q.get("X-Amz-Expires")) * 1000 > Date.now())) return say(403, xml("<Error><Code>AccessDenied</Code></Error>"));
    if (req.method === "POST" && q.has("delete")) {
      for (const m of Buffer.concat(body).toString().matchAll(/<Key>(.*?)<\/Key>/g)) kept.delete(m[1]);
      return say(200, xml("<DeleteResult/>"));
    }
    if (req.method === "GET" && !key) {
      const all = [...kept].filter(([k]) => k.startsWith(q.get("prefix") ?? ""));
      return say(200, xml(`<ListBucketResult><IsTruncated>false</IsTruncated>${all.map(([k, v]) => `<Contents><Key>${k}</Key><Size>${v.data.length}</Size></Contents>`).join("")}</ListBucketResult>`));
    }
    if (req.method === "PUT") { kept.set(key, { data: Buffer.concat(body), type: req.headers["content-type"] ?? "image/jpeg" }); res.writeHead(200, { ETag: '"1"' }); return res.end(); }
    const o = kept.get(key);
    if (!o) return say(404, xml("<Error><Code>NoSuchKey</Code></Error>"));
    const r = /bytes=(\d+)-(\d*)/.exec(req.headers.range ?? ""), from = r ? Number(r[1]) : 0, to = r?.[2] ? Math.min(Number(r[2]), o.data.length - 1) : o.data.length - 1;
    const part = o.data.subarray(from, to + 1);
    res.writeHead(r ? 206 : 200, { "Content-Type": o.type, "Content-Length": part.length, ETag: '"1"', ...(r && { "Content-Range": `bytes ${from}-${to}/${o.data.length}` }) });
    res.end(req.method === "HEAD" ? undefined : part);
  });
}).listen(Number(process.argv[2] ?? 8097), "127.0.0.1");
