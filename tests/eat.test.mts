import assert from "node:assert/strict";
import test from "node:test";
import express from "express";
import { cityForZone, eatCities, eatFrom, eatLine, eatPlaces } from "../server/src/lib/eat.ts";
import { eatPageRouter } from "../server/src/routes/eatPage.ts";

test("a phone's time zone finds the city, or nothing at all", () => {
  assert.equal(cityForZone("Asia/Dubai"), "dubai");
  assert.equal(cityForZone("Asia/Calcutta"), "new delhi");
  assert.equal(cityForZone("Asia/Singapore"), "singapore");
  assert.equal(cityForZone("America/New_York"), "new york");
  for (const z of ["", "UTC", "Etc/GMT+4", "Atlantic/Reykjavik", "<script>"]) assert.equal(cityForZone(z), null, z);
});

test("every city has enough places, everyday ones first, none of them bars and none twice", () => {
  assert.ok(eatCities().length > 60);
  for (const c of eatCities()) {
    const p = eatPlaces(c);
    assert.ok(p.length >= 5 && p.length <= 14, c);
    assert.equal(new Set(p.map((x) => x.name)).size, p.length, c);
    assert.ok(p.every((x) => x.name && x.line), c);
  }
  assert.equal(eatPlaces("Dubai")[0].name, "Ravi");
  assert.deepEqual(eatPlaces("nowhere at all"), []);
});

test("the printed address always answers, and the page is safe with whatever is in a link", async () => {
  const app = express(); app.use(express.json()); app.use(eatPageRouter);
  const server = app.listen(0); const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  // A preview robot, so nothing is counted here.
  const get = (p: string) => fetch(base + p, { redirect: "manual", headers: { "user-agent": "testbot" } });
  try {
    const w = await get("/w");
    assert.equal(w.status, 302); assert.equal(w.headers.get("location"), "/eat?f=h"); assert.equal(w.headers.get("cache-control"), "no-store");
    const store = await get("/eat/get?f=h");
    assert.match(store.headers.get("location") ?? "", /^https:\/\/apps\.apple\.com\/.*ct=hoodie/);
    const sent = await (await get(`/eat?f=s&c=dubai&p=${encodeURIComponent("Bu Qtair")}`)).text();
    assert.match(sent, /og:description" content="Bu Qtair, Dubai/);
    const odd = await (await get(`/eat?f=x&c=dubai&p=${encodeURIComponent("</script><script>alert(1)</script>")}`)).text();
    assert.ok(!odd.includes("alert(1)"));
    const places = await (await get("/eat/places?zone=Asia/Dubai")).json() as { city: string; places: unknown[] };
    assert.equal(places.city, "Dubai"); assert.ok(places.places.length >= 5);
    assert.deepEqual((await (await get("/eat/places?zone=UTC")).json() as { places: unknown[] }).places, []);
    assert.equal((await get("/eat?c[]=1&p[]=2&f[]=h")).status, 200);
  } finally { server.close(); }
});

test("the daily line says nothing before the first scan", () => {
  assert.equal(eatFrom("h"), "h"); assert.equal(eatFrom("zzz"), "w");
  assert.equal(eatLine({}), "");
  assert.equal(eatLine({ hoodie: { scan: 3, people: 2, store: 1 } }), "Hoodie yesterday: 3 scans, 2 different people, 1 went to the App Store.");
});
