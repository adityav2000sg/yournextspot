// Tests only: stands in front of a Chili server on this machine and answers what AskUITests ask about, so no AI model, key
// or money is needed. Everything else, the places and their votes included, goes to the real server code behind it.
//   node scripts/ask-stub.mjs [port 8098] [server http://localhost:8099]
import http from "node:http";
const port = Number(process.argv[2] ?? 8098), server = new URL(process.argv[3] ?? "http://localhost:8099");
const none = { intent: "memory", kind: "any", dishes: [], alsoCalled: [], cuisines: [], place: "", people: [], where: "", nearMe: false, from: "", to: "", month: 0,
  vibes: [], diets: [], party: 0, price: "any", verdict: "any", isNew: false, measure: "none", time: "", booking: "none", occasion: "", say: "" };
/** How many questions each account has had read, so a test can see that a no sends nothing. */
const read = {}, receipts = {};
// "This year" in January would find an almost empty diary, so it stays with the year before until March.
const year = new Date(Date.now() - 60 * 864e5).getFullYear();
const answers = {
  "that tiramisu i had": { dishes: ["tiramisu"] },
  "the bar with sam": { kind: "bar", people: ["Sam"] },
  "that falafel i had last year": { dishes: ["falafel"], from: `${year - 1}-01-01`, to: `${year}-12-31` },
  "that paella i had": { dishes: ["paella"] },
  "how many coffees this year?": { intent: "count", dishes: ["coffee"], measure: "visits", from: `${year}-01-01`, to: `${year}-12-31` },
  "which city do i eat in most?": { intent: "count", measure: "cities" },
  "what should i order at cicheti?": { intent: "order", place: "Cicheti" },
  "is burnt ends worth it?": { intent: "opinion", place: "Burnt Ends" },
  "who knows ramen in tokyo?": { intent: "friends", dishes: ["ramen"], where: "Tokyo" },
  "dinner in singapore": { intent: "places", kind: "restaurant", where: "Singapore" },
  "dinner in tokyo": { intent: "places", kind: "restaurant", where: "Tokyo" },
  "cheaper": { keep: true, price: "cheap" },
  "where to eat in hallstatt": { intent: "places", where: "Hallstatt" },
  "where to eat in spain": { intent: "places", where: "Spain" },
  "i'm going to tokyo in march": { intent: "trip", where: "Tokyo", month: 3 },
  "what's safe for a nut allergy?": { intent: "safety" },
  "will it rain tomorrow?": { intent: "offtopic" },
  "something nice": { intent: "vague" },
  "move my table at odette to 9": { intent: "book", booking: "change", place: "Odette", time: "21:00" },
  "cancel my table at odette": { intent: "book", booking: "cancel", place: "Odette" },
  "odette": { place: "Odette" },
  // The conversation somebody really had on 31 December 2026.
  "hi": { intent: "chat", say: "Hello. What do you feel like tonight?" },
  "thanks": { intent: "chat", say: "Any time." },
  "i need a place to go for new years dinner": { intent: "places", occasion: "New Year's Eve dinner", where: "Singapore" },
  "with my wife": { keep: true, party: 2 },
  "somewhere new": { keep: true, isNew: true },
  "something else": { keep: true },
  "how many cafés this year?": { intent: "count", kind: "cafe", measure: "places", from: `${year}-01-01`, to: `${year}-12-31` },
  "where have i been in singapore?": { where: "Singapore" },
};
http.createServer((req, res) => {
  const parts = [];
  req.on("data", (d) => parts.push(d)).on("end", () => {
    const body = Buffer.concat(parts), who = req.headers.authorization ?? "";
    if (req.url === "/api/native/test/read") { res.writeHead(200, { "content-type": "application/json" }); return res.end(JSON.stringify({ count: read[who] ?? 0, receipts: receipts[who] ?? 0 })); }
    if (req.url.includes("receipt")) receipts[who] = (receipts[who] ?? 0) + 1;
    if (req.method === "POST" && req.url === "/api/native/ask/understand") {
      read[who] = (read[who] ?? 0) + 1;
      let q = {}; try { q = JSON.parse(body.toString()); } catch {}
      const { keep, ...said } = answers[String(q.question ?? "").toLowerCase()] ?? {};
      const known = keep || Object.keys(said).length > 0;
      // Null is the server's own way of saying it can't tell; the phone then reads the words itself.
      const answer = JSON.stringify({ filters: known ? { ...(keep && q.previous ? q.previous : none), ...said } : null });
      // About as long as the real reading takes, so the looking line is there to be seen.
      return setTimeout(() => { res.writeHead(200, { "content-type": "application/json" }); res.end(answer); }, 1500);
    }
    const on = http.request({ host: server.hostname, port: server.port, method: req.method, path: req.url, headers: { ...req.headers, "content-length": body.length, "accept-encoding": "identity" } }, (r) => {
      if (!String(r.headers["content-type"]).includes("json")) { res.writeHead(r.statusCode ?? 502, r.headers); return r.pipe(res); }
      const got = [];
      r.on("data", (d) => got.push(d)).on("end", () => {
        // The server is told never to bring up Pro. Here it may, so the offer after an answer can be tested; "hardly ever", so
        // the one at opening still stays away.
        const out = Buffer.from(Buffer.concat(got).toString().replace(/"proAskEvery":0\b/g, '"proAskEvery":9999'));
        const { "transfer-encoding": _, ...headers } = r.headers;
        res.writeHead(r.statusCode ?? 502, { ...headers, ...(r.statusCode === 304 || r.statusCode === 204 ? {} : { "content-length": out.length }) }); res.end(out);
      });
    });
    on.on("error", () => { res.writeHead(502); res.end(); });
    on.end(body);
  });
}).listen(port);
