// Signal that a test can take away while Chili is open: passes everything on to the test server, until told not to.
//   /__signal/off   nothing gets through, as in a basement
//   /__signal/deaf  the server hears it and saves it, and its answer never comes back
//   /__signal/slow/7   the server answers 7 seconds late, with everything
//   /__signal/on    all well again
//   node scripts/signal-stub.mjs [own port, 8096] [the server's port, 8099]
//   /__signal/without/chats   the server's page of switches says chats are off; /__signal/without/ and nothing after it, all on
import http from "node:http";
let signal = "on", without = null, late = 0;
http.createServer((req, res) => {
  if (req.url.startsWith("/__signal/without/")) { without = req.url.split("/")[3]; res.end(JSON.stringify({ without })); return; }
  if (req.url.startsWith("/__signal/")) { signal = req.url.split("/")[2]; late = signal === "slow" ? Math.min(60, Number(req.url.split("/")[3]) || 7) : 0; res.end(JSON.stringify({ signal })); return; }
  if (signal === "off") return req.socket.destroy();
  if (without !== null && req.url.split("?")[0] === "/api/native/switches") {
    res.writeHead(200, { "content-type": "application/json" });
    res.end(JSON.stringify({ switches: Object.fromEntries(["booking", "chats", "pastPlaces"].map((n) => [n, n !== without])) })); return;
  }
  const on = http.request({ host: "127.0.0.1", port: Number(process.argv[3] ?? 8099), path: req.url, method: req.method, headers: req.headers }, (r) => {
    if (signal === "deaf") { r.resume(); r.on("end", () => req.socket.destroy()); return; }
    setTimeout(() => { res.writeHead(r.statusCode, r.headers); r.pipe(res); }, late * 1000);
  });
  on.on("error", () => req.socket.destroy());
  req.pipe(on);
}).listen(Number(process.argv[2] ?? 8096), "127.0.0.1");
