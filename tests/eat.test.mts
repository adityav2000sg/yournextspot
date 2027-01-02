import assert from "node:assert/strict";
import test from "node:test";
import express from "express";
import { citiesForZone, eatCities, eatCity, eatFrom, eatLine } from "../server/src/lib/eat.ts";
import { eatPageRouter } from "../server/src/routes/eatPage.ts";

test("a phone's time zone finds the city, asks when it could be several, or finds nothing", () => {
  assert.deepEqual(citiesForZone("Asia/Dubai"), ["dubai"]);
  assert.deepEqual(citiesForZone("Asia/Singapore"), ["singapore"]);
  for (const z of ["Asia/Kolkata", "Asia/Calcutta"]) assert.deepEqual(citiesForZone(z), ["new delhi", "mumbai", "bengaluru"]);
  assert.deepEqual(citiesForZone("America/New_York"), ["new york", "miami", "washington dc"]);
  assert.deepEqual(citiesForZone("Asia/Saigon"), ["ho chi minh city"]);
  for (const z of ["", "UTC", "Etc/GMT+4", "Atlantic/Reykjavik", "<script>"]) assert.deepEqual(citiesForZone(z), [], z);
});

test("every city has enough places, coffee where we have a list of cafés, and none twice", () => {
  assert.ok(eatCities().length > 60);
  for (const c of eatCities()) {
    for (const { kind, places: p } of [eatCity(c), eatCity(c, "food")]) {
    assert.ok(p.length >= (kind === "coffee" ? 3 : 5) && p.length <= 14, c);
    assert.equal(new Set(p.map((x) => x.name)).size, p.length, c);
    assert.ok(p.every((x) => x.name && x.line), c);
    }
  }
  for (const c of ["dubai", "new delhi", "mumbai", "bengaluru", "singapore", "london"]) assert.equal(eatCity(c).kind, "coffee", c);
  for (const c of ["dubai", "new delhi", "mumbai", "bengaluru", "singapore", "london", "new york"]) assert.equal(eatCity(c, "food").kind, "food", c);
  assert.equal(eatCity("kolkata").kind, "food");
  assert.deepEqual(eatCity("nowhere at all").places, []);
});

test("the printed address always answers, and the page is safe with whatever is in a link", async () => {
  const app = express(); app.use(express.json()); app.use(eatPageRouter);
  const server = app.listen(0); const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  // A preview robot, so nothing is counted here.
  const get = (p: string) => fetch(base + p, { redirect: "manual", headers: { "user-agent": "testbot" } });
  try {
    const w = await get("/w");
    assert.equal(w.status, 302); assert.equal(w.headers.get("location"), "/eat?f=h"); assert.equal(w.headers.get("cache-control"), "no-store");
    for (const [at, to] of [["/C", "/eat?f=h"], ["/c", "/eat?f=h"], ["/F", "/eat?f=h&k=food"], ["/f", "/eat?f=h&k=food"]]) {
      const r = await get(at);
      assert.equal(r.status, 302, at); assert.equal(r.headers.get("location"), to, at);
    }
    const f = await get("/W/F");
    assert.equal(f.status, 302); assert.equal(f.headers.get("location"), "/eat?f=h&k=food");
    assert.match(await (await get("/eat?f=h&k=food")).text(), /Chili's pick for food/);
    const store = await get("/eat/get?f=h");
    assert.match(store.headers.get("location") ?? "", /^https:\/\/apps\.apple\.com\/.*ct=hoodie/);
    const sent = await (await get(`/eat?f=s&c=dubai&p=${encodeURIComponent("Alica Bakery")}`)).text();
    assert.match(sent, /og:description" content="Alica Bakery, Dubai/);
    const odd = await (await get(`/eat?f=x&c=dubai&p=${encodeURIComponent("</script><script>alert(1)</script>")}`)).text();
    assert.ok(!odd.includes("alert(1)"));
    const places = await (await get("/eat/places?zone=Asia/Dubai")).json() as { city: string; places: unknown[] };
    assert.equal(places.city, "Dubai"); assert.ok(places.places.length >= 5);
    const india = await (await get("/eat/places?zone=Asia/Kolkata")).json() as { places: unknown[]; choices: { city: string }[] };
    assert.equal(india.places.length, 0); assert.deepEqual(india.choices.map((c) => c.city), ["New Delhi", "Mumbai", "Bengaluru"]);
    assert.deepEqual((await (await get("/eat/places?zone=UTC")).json() as { places: unknown[] }).places, []);
    assert.equal((await get("/eat?c[]=1&p[]=2&f[]=h")).status, 200);
  } finally { server.close(); }
});

test("the daily line says nothing before the first scan", () => {
  assert.equal(eatFrom("h"), "h"); assert.equal(eatFrom("zzz"), "w");
  assert.equal(eatLine({}), "");
  assert.equal(eatLine({ hoodie: { scan: 3, people: 2, store: 1 } }), "Hoodie yesterday: 3 scans, 2 different people, 1 went to the App Store.");
});
