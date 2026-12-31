// Signal that a test can take away while Chili is open: passes everything on to the test server, until told not to.
//   /__signal/off   nothing gets through, as in a basement
//   /__signal/deaf  the server hears it and saves it, and its answer never comes back
//   /__signal/on    all well again
import http from "node:http";
let signal = "on";
http.createServer((req, res) => {
  if (req.url.startsWith("/__signal/")) { signal = req.url.split("/")[2]; res.end(JSON.stringify({ signal })); return; }
  if (signal === "off") return req.socket.destroy();
  const on = http.request({ host: "127.0.0.1", port: 8099, path: req.url, method: req.method, headers: req.headers }, (r) => {
    if (signal === "deaf") { r.resume(); r.on("end", () => req.socket.destroy()); return; }
    res.writeHead(r.statusCode, r.headers); r.pipe(res);
  });
  on.on("error", () => req.socket.destroy());
  req.pipe(on);
}).listen(Number(process.argv[2] ?? 8096), "127.0.0.1");
