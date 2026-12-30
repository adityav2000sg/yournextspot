import assert from "node:assert/strict";
import crypto from "node:crypto";
import test from "node:test";

// Reels sent to @chili.app, over the real routes; Meta itself is made up here. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
const SECRETS = { INSTAGRAM_INBOX: "1", INSTAGRAM_TOKEN: "env-token", INSTAGRAM_APP_SECRET: "made-up", INSTAGRAM_VERIFY_TOKEN: "pass" };

test.after(async () => { if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect(); });

test("connect once, send Reels, pick their places", { skip }, async () => {
  Object.assign(process.env, SECRETS);
  const { prisma } = await import("../server/src/prisma.ts");
  const { instagramApi, instagramHook } = await import("../server/src/routes/instagram.ts");
  const { pruneReels, renewToken } = await import("../server/src/lib/instagram.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const real = globalThis.fetch, asked: { url: string; auth: string; body: any }[] = [];
  globalThis.fetch = (async (url: any, init: any) => {
    if (!String(url).startsWith("https://graph.instagram.com")) return real(url, init);
    asked.push({ url: String(url), auth: init?.headers?.authorization ?? "", body: init?.body ? JSON.parse(init.body) : null });
    return new Response(JSON.stringify({ access_token: "renewed-token" }), { status: 200 });
  }) as typeof fetch;
  const app = express();
  app.use(express.json({ verify: (req, _res, buf) => { (req as any).raw = buf; } }));
  app.use("/api/native", instagramApi); app.use("/api", instagramHook);
  const server = app.listen(0); await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/api`, tag = `ig-${Date.now()}`;
  const igId = String(Date.now()), other = `${igId}9`;
  try {
    const [ana, ben] = await Promise.all(["ana", "ben"].map((n) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: n } })));
    const as = (u: { id: string; email: string | null }) => async (method: string, path: string) => {
      const r = await fetch(`${base}/native${path}`, { method, headers: { authorization: `Bearer ${signToken({ userId: u.id, email: u.email! })}` } });
      const t = await r.text(); return { status: r.status, body: t ? JSON.parse(t) : {} };
    };
    const a = as(ana), b = as(ben);
    const meta = async (event: object, secret = "made-up") => {
      const body = JSON.stringify({ object: "instagram", entry: [{ id: "1", time: 1, messaging: [event] }] });
      return (await fetch(`${base}/instagram/webhook`, { method: "POST", headers: { "content-type": "application/json", "x-hub-signature-256": `sha256=${crypto.createHmac("sha256", secret).update(body).digest("hex")}` }, body })).status;
    };
    const reel = (mid: string, title: string, from = igId) => ({ sender: { id: from }, message: { mid: `${tag}-${mid}`, attachments: [{ type: "ig_reel", payload: { title, url: "https://lookaside.fbsbx.com/x" } }] } });

    // Meta checks our address.
    assert.equal(await (await fetch(`${base}/instagram/webhook?hub.mode=subscribe&hub.verify_token=pass&hub.challenge=1158201444`)).text(), "1158201444");
    assert.equal((await fetch(`${base}/instagram/webhook?hub.mode=subscribe&hub.verify_token=no&hub.challenge=1`)).status, 403);

    // A stranger's Reel, or a creator's: nothing kept, nothing answered.
    assert.equal(await meta(reel("0", "at Burnt Ends")), 200);
    assert.equal(await prisma.sentReel.count({ where: { id: `${tag}-0` } }), 0); assert.equal(asked.length, 0);

    const url = new URL((await a("POST", "/instagram/link")).body.url), ref = url.searchParams.get("ref")!;
    assert.equal(`${url.origin}${url.pathname}`, "https://ig.me/m/chili.app");
    assert.equal(await meta({ sender: { id: igId }, referral: { ref } }, "wrong"), 403);
    assert.equal((await a("GET", "/instagram")).body.connected, false);
    assert.equal(await meta({ sender: { id: igId }, referral: { ref } }), 200);
    assert.equal((await a("GET", "/instagram")).body.connected, true);
    assert.match(asked.at(-1)!.body.message.text, /You're connected/); assert.equal(asked.at(-1)!.body.recipient.id, igId);
    // The same link passed on connects nobody.
    await meta({ sender: { id: other }, referral: { ref } });
    assert.equal(await prisma.instagramLink.count({ where: { igId: other } }), 0);

    // Sent, and sent again by Meta: once in Chili, one answer.
    const before = asked.length;
    await meta(reel("1", "📍 Burnt Ends, Singapore")); await meta(reel("1", "📍 Burnt Ends, Singapore"));
    assert.equal(asked.length, before + 1);
    const got = (await a("GET", "/instagram")).body.reels;
    assert.deepEqual([got.length, got[0].names, got[0].city], [1, ["Burnt Ends"], "Singapore"]);
    assert.equal((await b("GET", "/instagram")).body.reels.length, 0);

    // Somebody else can't tick it off. Done stays done, even when Meta sends it again.
    const path = `/instagram/reels/${encodeURIComponent(got[0].id)}/done`;
    await b("POST", path); assert.equal((await a("GET", "/instagram")).body.reels.length, 1);
    await a("POST", path); await meta(reel("1", "📍 Burnt Ends, Singapore"));
    assert.equal((await a("GET", "/instagram")).body.reels.length, 0);

    // The token renews itself after a week, and the renewed one is what's used.
    await renewToken(); await renewToken(new Date(Date.now() + 8 * 86_400_000));
    await meta(reel("2", "at Candlenut"));
    assert.equal(asked.at(-1)!.auth, "Bearer renewed-token");
    assert.ok(!JSON.stringify(await prisma.keptToken.findMany()).includes("renewed-token"));

    await pruneReels(new Date(Date.now() + 31 * 86_400_000));
    assert.equal((await a("GET", "/instagram")).body.reels.length, 0);
    await a("DELETE", "/instagram/link");
    assert.equal((await a("GET", "/instagram")).body.connected, false);
    await meta(reel("3", "at Candlenut")); assert.equal(await prisma.sentReel.count({ where: { userId: ana.id } }), 0);

    delete process.env.INSTAGRAM_INBOX;
    assert.equal(await meta(reel("4", "x")), 404);
    assert.deepEqual((await a("GET", "/instagram")).body, { on: false, connected: false, reels: [] });
  } finally {
    globalThis.fetch = real; for (const k of Object.keys(SECRETS)) delete process.env[k];
    server.closeAllConnections(); await new Promise((r) => server.close(r));
    await prisma.keptToken.deleteMany({ where: { name: "instagram" } }); await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
  }
});
