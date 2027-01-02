import assert from "node:assert/strict";
import crypto from "node:crypto";
import http2 from "node:http2";
import test from "node:test";
import type { AddressInfo } from "node:net";

// "Priya added to your visit", and the tab sent to a friend inside Chili, as each phone gets them. Skipped without a database; CI has one.
type Json = Record<string, any>;
const DAY = 86_400_000;

test("a friend adding to your visit, and being sent the tab", { skip: !process.env.DATABASE_URL }, async () => {
  Object.assign(process.env, {
    APNS_KEY_ID: "KEY", APNS_KEY: crypto.generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" }),
  });
  const got: { to: string; title: string; body: string; kind: string; data: Json }[] = [];
  const sessions: http2.ServerHttp2Session[] = [];
  const apple = http2.createServer((req, res) => {
    let body = "";
    req.on("data", (c) => { body += c; }).on("end", () => { const { aps, kind, ...data } = JSON.parse(body); got.push({ to: String(req.headers[":path"]).split("/").pop()!, ...aps.alert, kind, data }); res.end(); });
  }).listen(0);
  apple.on("session", (s) => sessions.push(s));
  const { prisma } = await import("../server/src/prisma.ts");
  const { hosts } = await import("../server/src/lib/push.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { outingsRouter } = await import("../server/src/routes/outings.ts");
  const { peopleRouter } = await import("../server/src/routes/people.ts");
  const { tabRouter } = await import("../server/src/routes/tab.ts");
  const { default: express } = await import("express");
  hosts.sandbox = `http://127.0.0.1:${(apple.address() as AddressInfo).port}`;
  const app = express(); app.use(express.json());
  for (const r of [nativeRouter, outingsRouter, peopleRouter, tabRouter]) app.use("/native", r);
  const server = app.listen(0); await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}/native`, tag = `added-${Date.now()}`;

  const join = async (name: string, locale = "en") => {
    const user = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: `${name} Shah`, shareVisits: true } });
    const token = signToken({ userId: user.id, email: user.email }), phone = crypto.randomBytes(32).toString("hex");
    const call = async (method: string, path: string, body?: unknown, expected = 200): Promise<Json> => {
      const r = await fetch(base + path, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
      const text = await r.text(); assert.equal(r.status, expected, `${method} ${path}: ${r.status} ${text}`); return text ? JSON.parse(text) : {};
    };
    const push = (over: Json = {}) => call("PUT", "/me/push", { token: phone, sandbox: true, friends: true, friendNews: true, locale, ...over });
    await push();
    return {
      id: user.id, call, push, got: () => got.filter((g) => g.to === phone),
      log: (key: string, over: Json = {}) => call("PUT", `/visits/${tag}-${name}-${key}`, { place: spot, visitDate: new Date(Date.now() - DAY / 2), verdict: 2, ...over }),
      tag: (key: string, body: Json) => call("PUT", `/outings/by-visit/${tag}-${name}-${key}`, { takenOff: [], ...body }).then((r) => r.outing),
      news: async (q = "?because=1&follows=1&table=1") => { const r = await call("GET", `/activity${q}`); return r.items.filter((i: Json) => i.kind !== "outing" && i.kind !== "yes").map((i: Json) => [i.kind, i.by.name, i.placeName, i.outingId]); },
    };
  };
  const spot = { key: "I1", name: "Bar Cicheti", experience: "restaurant", cuisine: "Italian", city: "Singapore", country: "SG", lat: 1.28, lng: 103.84, applePlaceId: "I1" };
  // Alerts go out after the answer does.
  const soon = async (ok: () => boolean) => { for (let i = 0; i < 100 && !ok(); i++) await new Promise((r) => setTimeout(r, 20)); };
  const quiet = () => new Promise((r) => setTimeout(r, 250));
  const added = (p: { got: () => typeof got }) => p.got().filter((g) => g.data.event === "added");

  try {
    const a = await join("Aditya"), p = await join("Priya"), m = await join("Mei", "es"), s = await join("Sam");
    for (const x of [p, m, s]) await prisma.friendship.create({ data: { requesterId: a.id, addresseeId: x.id, status: "accepted" } });
    await a.log("one");
    const all = [a, p, m, s].map((x) => ({ userId: x.id }));
    const one = await a.tag("one", { friendIds: [p.id, m.id, s.id], bill: { currency: "S$", total: 200, mode: "even", parts: all } });

    // Saying she was there isn't adding anything. Her rating is, and Mei, who hasn't answered yet, isn't told.
    await p.call("POST", `/outings/${one.id}/accept`); await quiet();
    assert.deepEqual(added(a), []);
    await p.log("one", { outingId: one.id }); await soon(() => added(a).length > 0);
    assert.deepEqual(added(a).map((g) => [g.title, g.body, g.kind, g.data.outingId]), [["Priya added to your visit", "Bar Cicheti", "outing", one.id]]);
    assert.deepEqual([added(m), added(p)], [[], []]);
    assert.deepEqual(await a.news(), [["addedTo", "Priya Shah", "Bar Cicheti", one.id]]);
    assert.deepEqual(await a.news("?because=1&follows=1"), [], "An app that doesn't know it isn't sent it");
    assert.equal((await a.call("GET", "/activity?because=1")).unseen, 0);

    // Mei adds hers: both hear, each in their own words. Mei isn't shown what came before she was in.
    await m.log("one", { outingId: one.id }); await soon(() => added(a).length > 1 && added(p).length > 0);
    assert.deepEqual([added(a).length, added(p).length, added(m).length], [2, 1, 0]);
    assert.deepEqual([(await p.news()).length, (await m.news()).length], [1, 0]);

    // Changing it, or taking it off and putting it back, isn't news again.
    await p.log("one", { outingId: one.id, verdict: 5, note: "Better the second time" });
    await p.log("one", { outingId: null }); assert.deepEqual((await a.news()).length, 1, "Gone from Activity while she's off it");
    await p.log("one", { outingId: one.id }); await quiet();
    assert.equal(added(a).length, 2); assert.equal((await a.news()).length, 2);

    // Muted: nothing at all. Blocked: the same. Just me never joins.
    await a.call("PUT", `/friends/${s.id}/mute`);
    await s.log("one", { outingId: one.id, justMe: true }); await quiet(); assert.equal(added(p).length, 1, "Just me");
    await s.log("one2", { outingId: one.id }); await soon(() => added(p).length > 1); await quiet();
    assert.deepEqual([added(a).length, added(p).length, added(m).length], [2, 2, 1]);
    assert.deepEqual([added(m)[0].title, added(m)[0].body], ["Sam ha añadido algo a tu visita", "Bar Cicheti"]);
    assert.equal((await a.news()).length, 2, "Muted in Activity too");

    // Visits from weeks ago, linked after the fact.
    await a.log("old", { visitDate: new Date(Date.now() - 30 * DAY), place: { ...spot, key: "I2", applePlaceId: "I2", name: "Kiln" } });
    const old = await a.tag("old", { friendIds: [p.id] }); await p.log("old", { outingId: old.id, place: { ...spot, key: "I2", applePlaceId: "I2", name: "Kiln" } }); await quiet();
    assert.equal(added(a).length, 2); assert.equal((await a.news()).length, 2);

    // The tab. Everyone has 50 each; he paid.
    await a.call("PUT", `/outings/${one.id}/payer`, { who: `u:${a.id}` });
    const row = async (x: { id: string }) => (await a.call("GET", "/tab")).people.find((q: Json) => q.key === `u:${x.id}`);
    assert.deepEqual((await row(p)).tell, { sentAt: null });
    const tabs = (x: typeof a) => x.got().filter((g) => g.kind === "tab");
    const two = await Promise.all([a.call("POST", "/tab/tell", { with: `u:${p.id}` }), a.call("POST", "/tab/tell", { with: `u:${p.id}` })]);
    await soon(() => tabs(p).length > 0); await quiet();
    assert.deepEqual(two.map((r) => r.sent).sort(), [false, true], "Two taps are one alert");
    assert.deepEqual(tabs(p).map((g) => [g.title, g.body]), [["Aditya sent you the tab", "You owe S$50.00. Open the tab to see the bills."]]);
    assert.ok((await row(p)).tell.sentAt);
    assert.deepEqual((await p.news()).filter((n: string[]) => n[0] === "tab"), [["tab", "Aditya Shah", undefined, undefined]]);
    assert.ok(!(await p.news("?because=1&follows=1")).some((n: string[]) => n[0] === "tab"));
    // A week later it can go again.
    await prisma.tabSent.updateMany({ where: { fromId: a.id, toId: p.id }, data: { sentAt: new Date(Date.now() - 7 * DAY - 1000) } });
    assert.equal((await row(p)).tell.sentAt, null);
    assert.equal((await a.call("POST", "/tab/tell", { with: `u:${p.id}` })).sent, true); await soon(() => tabs(p).length > 1); assert.equal(tabs(p).length, 2);

    // Mei turned these off, or mutes him: he sends the link, as he does to somebody without Chili.
    await m.push({ kinds: { tab: false } }); assert.equal((await row(m)).tell, undefined);
    await a.call("POST", "/tab/tell", { with: `u:${m.id}` }, 409);
    await m.push({ kinds: { tab: true } }); assert.ok((await row(m)).tell);
    await m.call("PUT", `/friends/${a.id}/mute`); assert.equal((await row(m)).tell, undefined);
    await m.call("DELETE", `/friends/${a.id}/mute`);
    // An app from before the tab.
    await m.push({ friendNews: false }); assert.equal((await row(m)).tell, undefined); await m.push();
    // She owes him nothing to be told about, and he can't be asked for what he's owed.
    await p.call("POST", "/tab/tell", { with: `u:${a.id}` }, 404);
    // She says she's paid: it's his turn to answer.
    await m.call("POST", "/tab/settle", { with: `u:${a.id}` }); assert.equal((await row(m)).tell, undefined);
    await a.call("POST", "/tab/tell", { with: `u:${m.id}` }, 404);
    // He hears she's paid, and the alert knows whose page to open. It hasn't come: she hears that, in her own words, once.
    await soon(() => tabs(a).length > 0); assert.deepEqual(tabs(a).map((g) => [g.title, g.data.with]), [["Mei says they've paid you S$50.00", m.id]]);
    const before = tabs(m).length;
    await a.call("POST", "/tab/not-yet", { with: `u:${m.id}` }); await a.call("POST", "/tab/not-yet", { with: `u:${m.id}` });
    await soon(() => tabs(m).length > before); await quiet();
    assert.deepEqual(tabs(m).slice(before).map((g) => [g.title, g.body, g.data.with]), [["Tu pago aún no le ha llegado a Aditya", "S$50.00 vuelve a estar en la cuenta. Ábrela para ver los detalles.", a.id]]);
    await m.call("POST", "/tab/settle", { with: `u:${a.id}` });

    // Not friends any more.
    await prisma.friendship.deleteMany({ where: { requesterId: a.id, addresseeId: s.id } });
    assert.equal((await row(s)).tell, undefined);

    // Tagged and not answered: nothing on her tab yet, so the link.
    const z = await join("Zoe"); await prisma.friendship.create({ data: { requesterId: a.id, addresseeId: z.id, status: "accepted" } });
    await a.log("three"); const three = await a.tag("three", { friendIds: [z.id], bill: { currency: "S$", total: 30, mode: "even", parts: [{ userId: a.id }, { userId: z.id }] } });
    await a.call("PUT", `/outings/${three.id}/payer`, { who: `u:${a.id}` });
    assert.equal((await row(z)).totals[0].amount, 15); assert.equal((await row(z)).tell, undefined);
    await z.call("POST", `/outings/${three.id}/accept`); assert.ok((await row(z)).tell);
  } finally {
    server.closeAllConnections(); await new Promise((r) => server.close(r));
    const ids = (await prisma.user.findMany({ where: { email: { startsWith: tag } }, select: { id: true } })).map((u) => u.id);
    await prisma.outing.deleteMany({ where: { creatorId: { in: ids } } });
    await prisma.user.deleteMany({ where: { id: { in: ids } } });
    await prisma.$disconnect(); sessions.forEach((x) => x.destroy()); apple.close();
  }
});
