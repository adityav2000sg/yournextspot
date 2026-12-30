import assert from "node:assert/strict";
import test from "node:test";

test("a guide in someone's name: free shows five in one city, Pro shows it all, and only what they chose", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { cityGuidesApi, cityGuidesPages } = await import("../server/src/routes/cityGuides.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use("/api/native", cityGuidesApi);
  app.use("/", cityGuidesPages);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const id = "g" + Math.random().toString(36).slice(2, 9);
  const [a, b] = await Promise.all([0, 1].map((n) => prisma.user.create({ data: { email: `${id}-${n}@example.com`, displayName: n ? "Other Person" : "Asha <b>Rao", username: n ? null : id } })));
  const as = (u: { id: string; email: string }) => ({ authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}`, "content-type": "application/json" });
  const place = (i: number, over = {}) => ({ key: `k${i}`, name: `Place ${i}`, kind: "restaurant", verdict: 5, lat: 1.3, lng: 103.8, order: "the laksa", price: 2, ...over });
  const twelve = Array.from({ length: 12 }, (_, i) => place(i + 1));
  const put = (u: typeof a, body: unknown) => fetch(`${base}/api/native/my-guides`, { method: "PUT", headers: as(u), body: JSON.stringify(body) });
  const people = { "user-agent": "Mozilla/5.0 (iPhone) Safari" };
  const open = async (path: string, headers = people) => { const r = await fetch(base + path, { headers, redirect: "manual" }); return { status: r.status, html: await r.text(), to: r.headers.get("location") }; };
  const mine = async () => (await fetch(`${base}/api/native/my-guides`, { headers: as(a) }).then((r) => r.json())) as { guides: { opens: number; gets?: number; saves?: number; live: boolean; shown: number }[] };
  try {
    const photo = await prisma.cloudPhoto.create({ data: { userId: b.id, visitClientKey: "v", objectKey: `${id}/x.jpg`, contentType: "image/jpeg", bytes: 10, uploaded: true } });
    const own = await prisma.cloudPhoto.create({ data: { userId: a.id, visitClientKey: "v", objectKey: `${id}/y.jpg`, contentType: "image/jpeg", bytes: 10, uploaded: true } });
    const first = await put(a, { city: "Singapore", country: "sg", places: [place(1, { photoId: photo.id, name: "Bad <script>", companion: "Sam", visitDate: "2026-01-01" }), place(2, { photoId: own.id }), ...twelve.slice(2), place(3)] });
    assert.equal(first.status, 200);
    const g = (await first.json()) as { shown: number; total: number };
    assert.deepEqual([g.shown, g.total], [5, 12]);
    const saved = await prisma.cityGuide.findFirstOrThrow({ where: { userId: a.id } });
    const stored = saved.places as { photoId: string | null }[];
    assert.deepEqual([stored[0].photoId, stored[1].photoId], [null, own.id], "someone else's photo is dropped");
    assert.doesNotMatch(JSON.stringify(stored), /companion|visitDate|Sam/);

    let p = await open(`/@${id}/singapore`);
    assert.equal(p.status, 200);
    assert.match(p.html, /Asha's Singapore/);
    assert.match(p.html, /Bad &lt;script&gt;/);
    assert.match(p.html, /Place 5</);
    assert.doesNotMatch(p.html, /Place 6</);
    assert.doesNotMatch(p.html, / more, on your own map/);
    assert.match(p.html, /Get the laksa/);
    assert.equal((await put(a, { city: "Dubai", places: twelve })).status, 402, "a second city needs Pro");

    // Where Pro isn't on sale: any city, whole, and it stays whole when it's saved again after Pro is.
    const eu = (await put(b, { city: "Warsaw", places: twelve, noShop: true }).then((r) => r.json())) as { shown: number; whole: boolean };
    assert.deepEqual([eu.shown, eu.whole], [12, true]);
    assert.equal((await put(b, { city: "Porto", places: twelve, noShop: true })).status, 200, "a second city");
    const again = (await put(b, { city: "Warsaw", places: twelve }).then((r) => r.json())) as { shown: number; whole: boolean };
    assert.deepEqual([again.shown, again.whole], [12, true], "it shrank once Pro went on sale");
    assert.equal((await put(b, { city: "Rome", places: twelve })).status, 402, "a new one needs Pro now");

    await prisma.user.update({ where: { id: a.id }, data: { proUntil: new Date(Date.now() + 1e9) } });
    p = await open(`/g/${saved.token}`);
    assert.match(p.html, /7 more, on your own map/);
    assert.doesNotMatch(p.html, /Place 6</, "the web still stops at five");
    const inApp = (await fetch(`${base}/api/native/guides/open/${saved.token}`).then((r) => r.json())) as { places: unknown[] };
    assert.equal(inApp.places.length, 12);
    const named = (await fetch(`${base}/api/native/guides/open/@${id}/singapore`).then((r) => r.json())) as { token: string };
    assert.equal(named.token, saved.token, "the link in their name opens the same guide in the app");
    assert.equal((await put(a, { city: "Dubai", places: twelve })).status, 200);
    assert.equal((await put(a, { city: "Rome", places: [place(1, { verdict: 1 })] })).status, 400, "nowhere they disliked");

    const get = await open(`/g/${saved.token}/get`);
    assert.equal(get.status, 302);
    assert.match(get.to!, /^https:\/\/apps\.apple\.com\//);
    await open(`/g/${saved.token}`, { "user-agent": "WhatsApp/2.0" });
    for (const u of [a, b, b]) await fetch(`${base}/api/native/guides/open/${saved.token}/saved`, { method: "POST", headers: as(u) });
    await new Promise((r) => setTimeout(r, 200));
    const sg = (await mine()).guides.find((x) => x.shown === 12 && x.opens > 0)!;
    assert.deepEqual([sg.opens, sg.gets, sg.saves], [1, 1, 1], "one phone is one open, previews and the owner don't count");

    assert.equal((await put(a, { city: "Singapore", live: false, places: twelve })).status, 200);
    assert.equal((await open(`/g/${saved.token}`)).status, 404);
    assert.equal((await fetch(`${base}/api/native/guides/open/${saved.token}`)).status, 404);
    assert.equal((await open("/@nobody_here/singapore")).status, 404);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: [a.id, b.id] } } });
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.$disconnect();
  }
});
