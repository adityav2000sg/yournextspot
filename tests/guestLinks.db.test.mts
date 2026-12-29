import assert from "node:assert/strict";
import test from "node:test";
import type { AddressInfo } from "node:net";

// Links for someone who isn't a friend yet, through the real routes. Skipped without a database; CI has one.
const place = { key: "I1", name: "Orto", experience: "coffee", city: "Dubai", country: "AE", lat: 25.2, lng: 55.25, applePlaceId: "I1" };

test("a guest link works before and after the visit is saved, and brings them onto it", { skip: !process.env.DATABASE_URL }, async () => {
  process.env.JWT_SECRET ??= "test-secret-test-secret-test-secret";
  const express = (await import("../node_modules/express/index.js")).default;
  const { prisma } = await import("../server/src/prisma.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { outingsRouter } = await import("../server/src/routes/outings.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const app = express();
  app.use(express.json());
  app.use(outingsRouter);
  app.use(nativeRouter);
  const server = app.listen(0);
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const tag = `guest-${Date.now()}`;
  const user = async (n: string) => {
    const u = await prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: `${n} Test` } });
    const token = signToken({ userId: u.id, email: u.email! });
    const call = async (method: string, path: string, body?: unknown) => {
      const r = await fetch(base + path, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
      const text = await r.text();
      return { status: r.status, body: text ? JSON.parse(text) : null };
    };
    return { id: u.id, call };
  };
  const visit = { place, visitDate: "2026-12-28T09:00:00.000Z", verdict: 5, vibes: [], answers: {}, withNames: ["Zed", "Mo"] };
  const bill = { currency: "AED", total: 81, mode: "amount", parts: [{ name: "Zed", value: 30.37 }, { name: "Mo", value: 50.63 }] };
  try {
    const ana = await user("Ana"), zed = await user("Zed"), mo = await user("Mo"), other = await user("Other");
    const key = `${tag}-visit`;
    const link = (name: string, p?: object) => ana.call("POST", `/outings/by-visit/${key}/guest-link`, { name, ...(p ? { place: p } : {}) });
    const tokenOf = (r: { body: { url: string } }) => r.body.url.split("/o/")[1];

    // While it's still being logged: older apps are told to save first, newer ones get a link that waits.
    assert.equal((await link("Zed")).status, 404);
    const forZed = await link("Zed", place);
    assert.equal(forZed.status, 200);
    assert.equal(tokenOf(await link("zed", place)), tokenOf(forZed));
    const forMo = await link("Mo", place);

    // Zed opens theirs before the visit is saved: friends now, the visit to follow.
    const early = await zed.call("POST", `/outings/claim/${tokenOf(forZed)}`);
    assert.equal(early.status, 409);
    assert.equal(early.body.pending, true);
    assert.equal(await prisma.friendship.count({ where: { status: "accepted", requesterId: { in: [ana.id, zed.id] }, addresseeId: { in: [ana.id, zed.id] } } }), 1);

    // Saved with both names and a bill: Zed is on it with their share, Mo is still a name.
    assert.equal((await ana.call("PUT", `/visits/${key}`, visit)).status, 200);
    const saved = await ana.call("PUT", `/outings/by-visit/${key}`, { friendIds: [], guests: ["Zed", "Mo"], bill });
    assert.equal(saved.status, 200);
    assert.deepEqual(saved.body.outing.guests, ["Mo"]);
    assert.deepEqual(saved.body.outing.people.map((p: { id: string }) => p.id), [zed.id]);
    // The name they were typed in under goes with them, so the app can put them in its place. Not to someone only invited.
    assert.equal(saved.body.outing.people[0].was, "Zed");
    assert.deepEqual(saved.body.outing.shares, [{ userId: zed.id, amount: 30.37 }, { name: "Mo", amount: 50.63 }]);
    const waiting = await zed.call("GET", "/outings");
    assert.equal(waiting.body.invites.length, 1);
    assert.equal(waiting.body.invites[0].you.accepted, true);
    assert.ok(waiting.body.invites[0].people.every((p: { was?: string }) => p.was === undefined));

    // Mo opens the link sent before saving, after it: straight onto the visit.
    const late = await mo.call("POST", `/outings/claim/${tokenOf(forMo)}`);
    assert.equal(late.status, 200);
    assert.equal(late.body.outing.id, saved.body.outing.id);
    assert.equal((await other.call("POST", `/outings/claim/${tokenOf(forMo)}`)).status, 410);

    // Ana's phone hasn't heard yet and sends the old names again: nobody is thrown off.
    const again = await ana.call("PUT", `/outings/by-visit/${key}`, { friendIds: [], guests: ["Zed", "Mo"], bill });
    assert.deepEqual(again.body.outing.guests, []);
    assert.deepEqual(new Set(again.body.outing.people.map((p: { id: string }) => p.id)), new Set([zed.id, mo.id]));
    assert.deepEqual(again.body.outing.shares.map((s: { amount: number }) => s.amount), [30.37, 50.63]);

    // A link alone makes the visit shared; a name taken off before saving isn't on it.
    const key2 = `${tag}-second`;
    await ana.call("POST", `/outings/by-visit/${key2}/guest-link`, { name: "Kai", place });
    await ana.call("PUT", `/visits/${key2}`, { ...visit, withNames: [] });
    assert.equal((await ana.call("PUT", `/outings/by-visit/${key2}`, { friendIds: [], guests: [] })).body.outing, null);
    assert.deepEqual((await ana.call("PUT", `/outings/by-visit/${key2}`, { friendIds: [], guests: ["Kai"] })).body.outing.guests, ["Kai"]);

    // Sent from a form that was then added to the visit already there that day.
    const stray = await ana.call("POST", `/outings/by-visit/${tag}-never-saved/guest-link`, { name: "Lee", place });
    const elsewhere = await ana.call("POST", `/outings/by-visit/${tag}-open-form/guest-link`, { name: "Lee", place: { name: "Another Café" } });
    await ana.call("PUT", `/outings/by-visit/${key2}`, { friendIds: [], guests: ["Kai", "Lee"] });
    assert.equal((await other.call("POST", `/outings/claim/${tokenOf(stray)}`)).status, 200);
    assert.equal((await mo.call("POST", `/outings/claim/${tokenOf(elsewhere)}`)).body.pending, true);
  } finally {
    server.close();
    const ids = (await prisma.user.findMany({ where: { email: { startsWith: tag } }, select: { id: true } })).map((u) => u.id);
    await prisma.outing.deleteMany({ where: { creatorId: { in: ids } } });
    await prisma.outingGuest.deleteMany({ where: { invitedById: { in: ids } } });
    await prisma.user.deleteMany({ where: { id: { in: ids } } });
    await prisma.$disconnect();
  }
});
