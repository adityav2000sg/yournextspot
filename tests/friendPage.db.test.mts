import assert from "node:assert/strict";
import crypto from "node:crypto";
import test from "node:test";
import type { AddressInfo } from "node:net";

// Every state of the page a friend's link opens: a bill or none, settled, more friends, changed, deleted, used, old, Android, a computer, a plain invite.
// Skipped without a database; CI has one.
const IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X)", ANDROID = "Mozilla/5.0 (Linux; Android 15)", MAC = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)";
const MONEY = /AED|bill|owe|share|paid|settle|split/i;

test("the page a friend's link opens, in every state", { skip: !process.env.DATABASE_URL }, async (t) => {
  process.env.JWT_SECRET ??= "test-secret-test-secret-test-secret";
  const express = (await import("../node_modules/express/index.js")).default;
  const { prisma } = await import("../server/src/prisma.ts");
  const app = express();
  app.use(((await import("../server/src/routes/pages.ts")) as Record<string, unknown>).pagesRouter as never);
  const server = app.listen(0), base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`, tag = `fp-${Date.now()}`;
  // Digits only: a code with letters can spell "AED", and the page prints it.
  const user = (n: string) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: `${n} Test`, friendCode: `F${crypto.randomInt(1e10, 1e11)}` } });
  /** What someone reads: no styles, scripts or tags. */
  const get = async (path: string, ua = IPHONE) => {
    const r = await fetch(base + path, { headers: { "user-agent": ua } }), html = await r.text();
    const main = html.slice(html.indexOf("<main>")).replace(/<style[\s\S]*?<\/style>|<script[\s\S]*?<\/script>|<footer[\s\S]*/g, "");
    return { status: r.status, html, text: main.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ") };
  };
  try {
    const maya = await user("Maya"), ravi = await user("Ravi");
    const make = async (o: { bill?: object; paidBy?: string; experience?: string; guests?: string[]; members?: string[]; verdict?: number | null; photos?: number; days?: number; moment?: string } = {}) => {
      const key = crypto.randomBytes(8).toString("hex"), day = new Date(Date.now() - (o.days ?? 3) * 86_400_000);
      const outing = await prisma.outing.create({ data: {
        creatorId: maya.id, place: { name: "Orto", experience: o.experience ?? "restaurant", area: "Jumeirah", city: "Dubai", country: "AE" }, visitDate: day, moment: o.moment ?? null,
        guests: ["Zed", ...(o.guests ?? [])], ...(o.bill ? { bill: o.bill } : {}), paidBy: o.paidBy ?? null,
        members: { create: [{ userId: maya.id, status: "joined", visitClientKey: key }, ...(o.members ?? []).map((userId) => ({ userId, status: "joined" }))] },
      } });
      await prisma.visitEntry.create({ data: { userId: maya.id, clientKey: key, outingId: outing.id, visitDate: day, verdict: o.verdict === undefined ? 5 : o.verdict, customName: "Orto", customCategory: "restaurant" } });
      for (let i = 0; i < (o.photos ?? 0); i++) await prisma.cloudPhoto.create({ data: { userId: maya.id, visitClientKey: key, objectKey: `${key}/${i}`, contentType: "image/jpeg", bytes: 1, uploaded: true } });
      const token = crypto.randomBytes(12).toString("base64url");
      await prisma.outingGuest.create({ data: { token, outingId: outing.id, name: "Zed", invitedById: maya.id } });
      return { id: outing.id, token, path: `/o/${token}` };
    };
    const bill = (parts: object[], total = 100) => ({ currency: "AED", total, mode: "even", parts });
    const both = bill([{ userId: maya.id }, { name: "Zed" }]);

    await t.test("no bill: money isn't mentioned on any phone", async () => {
      const v = await make({ moment: "Dinner" });
      for (const ua of [IPHONE, ANDROID, MAC]) {
        const p = await get(v.path, ua);
        assert.equal(p.status, 200);
        assert.doesNotMatch(p.text, MONEY);
        assert.ok(p.text.includes("Dinner with Maya") && p.text.includes("Restaurant in Jumeirah, Dubai") && !p.text.includes("other"));
      }
    });
    await t.test("a bill: none of it theirs, owed, paid by them, settled, said to be paid", async () => {
      assert.doesNotMatch((await get((await make({ bill: bill([{ userId: maya.id }, { name: "Ravi" }]) })).path)).text, MONEY, "their name isn't on it");
      assert.doesNotMatch((await get((await make({ bill: { ...both, mode: "amount", parts: [{ userId: maya.id, value: 100 }, { name: "Zed", value: 0 }] }, paidBy: `u:${maya.id}` })).path)).text, MONEY, "nothing is never written as 0.00");
      assert.match((await get((await make({ bill: both })).path)).text, /Your share 50\.00 AED/);
      const owed = await make({ bill: both, paidBy: `u:${maya.id}` });
      assert.match((await get(owed.path)).text, /You owe Maya 50\.00 AED/);
      assert.match((await get(owed.path, ANDROID)).text, /Settle up with Maya/);
      const mark = { outingId: owed.id, debtor: "n:zed", payer: `u:${maya.id}` };
      await prisma.tabMark.create({ data: { ...mark, cents: 5000, claimed: true, batch: "b" } });
      assert.match((await get(owed.path)).text, /You owe Maya 50\.00 AED You've said it's paid/);
      await prisma.tabMark.updateMany({ where: mark, data: { claimed: false, cents: 2000 } });
      assert.match((await get(owed.path)).text, /You owe Maya 30\.00 AED/, "part of it paid: what's left");
      await prisma.tabMark.updateMany({ where: mark, data: { cents: 5000 } });
      const settled = await get(owed.path, ANDROID);
      assert.match(settled.text, /Your share 50\.00 AED All settled/);
      assert.doesNotMatch(settled.text, /owe|Settle up/);
      assert.match((await get((await make({ bill: both, paidBy: "n:zed" })).path)).text, /You paid 100\.00 AED/);
    });
    await t.test("more friends, by number and never by name", async () => {
      assert.match((await get((await make({ guests: ["Priyanka"] })).path)).text, /Maya, you and 1 other /);
      const four = await get((await make({ guests: ["Priyanka", "Ravi"], members: [ravi.id] })).path);
      assert.match(four.text, /Maya, you and 2 others/, "Ravi by name and by account is one person");
      assert.ok(!four.html.includes("Priyanka") && !four.html.includes("Ravi"));
    });
    await t.test("rated or not, photos or not, and what kind of place", async () => {
      assert.match((await get((await make({ photos: 3 })).path)).text, /has rated it and added 3 photos/);
      assert.match((await get((await make({ photos: 1 })).path)).text, /added a photo\. Open it in Chili to see everything on it/);
      assert.match((await get((await make()).path)).text, /Maya has rated it\. Open it in Chili to see what they said/);
      assert.doesNotMatch((await get((await make({ verdict: null })).path)).text, /has rated/);
      assert.match((await get((await make({ experience: "coffee", moment: "Morning" })).path)).text, /A morning with Maya.*Café in Jumeirah/);
      assert.match((await get((await make({ experience: "bar", moment: "Late night" })).path)).text, /A late night with Maya.*Bar in Jumeirah/);
      assert.match((await get((await make({ days: 500 })).path)).text, /When \d+ \w+ \d{4} /, "long ago has its year");
    });
    await t.test("changed, deleted, used, old and never there", async () => {
      const v = await make({ members: [ravi.id] });
      await prisma.outing.update({ where: { id: v.id }, data: { place: { name: "Moonrise", city: "Dubai" } } });
      assert.match((await get(v.path)).text, /Maya logged Moonrise with you/, "the page follows an edit");
      await prisma.outingMember.updateMany({ where: { outingId: v.id, userId: maya.id }, data: { status: "left" } });
      const gone = await get(v.path);
      assert.ok(gone.status === 404 && gone.text.includes("We can't find this visit") && !gone.html.includes("Maya") && !gone.html.includes("Moonrise"));
      await prisma.outing.delete({ where: { id: v.id } });
      assert.equal((await get(v.path)).status, 404);
      const used = await make();
      await prisma.outingGuest.update({ where: { token: used.token }, data: { claimedById: ravi.id } });
      const u = await get(used.path);
      assert.ok(u.status === 410 && u.text.includes("ask Maya for a link of your own") && u.html.includes(`yournextspot://outing/${used.token}`) && !u.html.includes("Orto"));
      const old = await make();
      await prisma.outingGuest.update({ where: { token: old.token }, data: { createdAt: new Date(Date.now() - 61 * 86_400_000) } });
      const o = await get(old.path);
      assert.ok(o.status === 410 && o.text.includes("run out") && !o.html.includes("Orto"));
      for (const x of [gone, u, o]) assert.doesNotMatch(x.text, MONEY);
      assert.ok(!(await get(old.path, ANDROID)).html.includes("apps.apple.com"));
    });
    await t.test("a computer gets a code for the phone, and an iPad the iPhone's page", async () => {
      const mac = await get((await make()).path, MAC);
      assert.ok(mac.html.includes('<svg class="qr"') && mac.html.includes('<div id="phone" hidden>') && mac.html.includes("maxTouchPoints"));
      assert.ok(!(await get((await make()).path)).html.includes("<svg"));
    });
    await t.test("a plain invite, with no visit at all", async () => {
      const path = `/invite/${maya.friendCode}?k=AAAAAAAAAAAAAAAA`;
      const phone = await get(path);
      assert.ok(phone.text.includes("Maya wants you on Chili") && phone.html.includes(`/invite/${maya.friendCode}?k=AAAAAAAAAAAAAAAA"`));
      assert.doesNotMatch(phone.text, MONEY);
      const droid = await get(path, ANDROID);
      assert.ok(!droid.html.includes("apps.apple.com") && droid.text.includes("on iPhone for now"));
      assert.ok((await get(path, MAC)).html.includes('<svg class="qr"'));
      const nobody = await get("/invite/NOBODYHERE9");
      assert.ok(nobody.text.includes("Come join Chili") && !nobody.text.includes("Paste") && !nobody.text.includes("friends with"), "no friend is promised");
    });
  } finally {
    await prisma.outing.deleteMany({ where: { members: { some: { user: { email: { startsWith: tag } } } } } });
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
    server.close();
    await prisma.$disconnect();
  }
});
