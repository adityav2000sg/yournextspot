import assert from "node:assert/strict";
import test from "node:test";
import type { AddressInfo } from "node:net";

// Your three places on your invite link: saving them, the page, the picture, and what a wrong or old link shows.
// Skipped without a database; CI has one.
test("your three", { skip: !process.env.DATABASE_URL }, async (t) => {
  process.env.JWT_SECRET ??= "test-secret-test-secret-test-secret";
  const express = (await import("../node_modules/express/index.js")).default;
  const { prisma } = await import("../server/src/prisma.ts");
  const { env } = await import("../server/src/env.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const app = express();
  app.use(express.json());
  app.use(((await import("../server/src/routes/pages.ts")) as Record<string, unknown>).pagesRouter as never);
  app.use("/api/native", ((await import("../server/src/routes/native.ts")) as Record<string, unknown>).nativeRouter as never);
  const server = app.listen(0), base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`, tag = `three-${Date.now()}`;
  const maya = await prisma.user.create({ data: { email: `${tag}@example.com`, displayName: "Maya Test", friendCode: `T${Date.now()}` } });
  const dan = await prisma.user.create({ data: { email: `${tag}-d@example.com`, displayName: "Dan Test", friendCode: `D${Date.now()}` } });
  const call = (method: string, path: string, user: { id: string; email: string }, body?: object) => fetch(`${base}/api/native${path}`, {
    method, headers: { "content-type": "application/json", authorization: `Bearer ${signToken({ userId: user.id, email: user.email })}` }, ...(body ? { body: JSON.stringify(body) } : {}) });
  const places = [{ name: "Osteria Nina", experience: "restaurant", cuisine: "Italian", area: "Duxton", city: "Singapore" },
    { name: "Half<b>day", experience: "coffee", area: "Tiong Bahru", city: "Singapore" }, { name: "Low Ceiling", experience: "bar", area: "", city: "Singapore" }];
  const page = async (path: string, ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X)") => (await fetch(base + path, { headers: { "user-agent": ua } })).text();
  let link = "";
  try {
    await t.test("saved, and on the invite link", async () => {
      const r = await call("PUT", "/three", maya, { places });
      assert.equal(r.status, 200);
      const u = new URL(((await r.json()) as { url: string }).url);
      link = u.pathname + u.search;
      assert.match(link, /^\/invite\/T\d+\?k=[\w-]{16}&t=[\w-]{12}$/);
      const again = new URL(((await (await call("PUT", "/three", maya, { places: places.slice(0, 2) })).json()) as { url: string }).url);
      assert.equal(again.pathname + again.search, link, "the same link shows the newest");
      assert.match(await page(link), /<h1>Maya&#39;s favourite places in Singapore/);
      await call("PUT", "/three", maya, { places });
    });
    await t.test("the page says who, what and where, and nothing it was fed runs", async () => {
      const h = await page(link);
      assert.match(h, /<h1>Maya&#39;s favourite places in Singapore<\/h1>/);
      assert.ok(h.includes("Italian in Duxton") && h.includes("Café in Tiong Bahru") && h.includes("Half&lt;b&gt;day") && !h.includes("Half<b>day"));
      assert.ok(h.includes("Get Chili, it's free") && h.includes("Add yours and Maya can see them.") && h.includes("/og/three/") && !h.includes("undefined"));
      assert.match(h, /yournextspot:\/\/invite\/T\d+\?k=[\w-]{16}&amp;t=/);
      const a = await page(link, "Mozilla/5.0 (Linux; Android 15)");
      assert.ok(a.includes("Osteria Nina") && a.includes("Chili is on iPhone for now") && !a.includes("apps.apple.com"));
    });
    await t.test("the picture", async () => {
      const t12 = new URLSearchParams(link.split("?")[1]).get("t"), code = link.split(/[/?]/)[2];
      const r = await fetch(`${base}/og/three/${code}/${t12}.png`);
      assert.equal(r.headers.get("content-type"), "image/png");
      const size = (await r.arrayBuffer()).byteLength;
      assert.ok(size > 5000 && size < 300_000, `${size} bytes: WhatsApp drops anything over about 300 KB`);
      assert.equal((await fetch(`${base}/og/three/${code}/aaaaaaaaaaaa.png`, { redirect: "manual" })).status, 302);
    });
    await t.test("a name in Arabic is drawn, in letters our font has; one in Japanese isn't", async () => {
      const { drawable } = await import("../server/src/lib/three.ts");
      const named = (name: string) => [{ ...places[0], name }] as never;
      for (const n of ["محمخة شاي", "مقهى ٢٤ - Al Barsha", "چائے خانہ لاہور"]) assert.ok(drawable(named(n), "Maya"), n);
      for (const n of ["すし処", "ร้านกาแฟ"]) assert.ok(!drawable(named(n), "Maya"), n);
    });
    await t.test("a wrong token, a plain invite: no places on it", async () => {
      for (const p of [link.replace(/&t=.*/, ""), link.replace(/&t=.*/, "&t=aaaaaaaaaaaa"), link.replace(/&t=.*/, "&t=a&t=b")]) {
        const h = await page(p);
        assert.ok(h.includes("Maya wants you on") && !h.includes("Osteria"), p);
      }
    });
    await t.test("opening it makes two friends", async () => {
      const q = new URLSearchParams(link.split("?")[1]), code = link.split(/[/?]/)[2];
      const f = (await (await call("POST", "/friends/invite", dan, { code, key: q.get("k") })).json()) as { status: string };
      assert.equal(f.status, "friends");
    });
    await t.test("refused: none, four, a web address, not signed in", async () => {
      const one = places[0];
      for (const bad of [[], [one, one, one, one], [{ ...one, name: "win at https://x.co" }], [{ ...one, experience: "casino" }]]) assert.equal((await call("PUT", "/three", maya, { places: bad })).status, 400);
      assert.equal((await fetch(`${base}/api/native/three`, { method: "PUT" })).status, 401);
    });
    await t.test("switched off: a plain invite", async () => {
      env.shareThree = false;
      const h = await page(link);
      env.shareThree = true;
      assert.ok(h.includes("Maya wants you on") && !h.includes("Osteria"));
    });
  } finally {
    server.close();
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
    await prisma.$disconnect();
  }
});
