import assert from "node:assert/strict";
import test from "node:test";

// 16 and over, over the real sign-in. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
type Json = Record<string, any>;

test("no new account for somebody under 16, and everyone who has one still gets in", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { default: express } = await import("express");
  const { catchAsyncErrors } = await import("../server/src/lib/asyncErrors.ts");
  const app = express();
  app.use(express.json());
  app.use("/api/native", nativeRouter);
  catchAsyncErrors(app);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/api/native`;
  const tag = `age${Date.now()}`;
  const signIn = async (who: string, age?: unknown, lang = "en"): Promise<{ status: number; body: Json }> => {
    const r = await fetch(`${base}/auth/dev`, { method: "POST", headers: { "content-type": "application/json", "accept-language": lang }, body: JSON.stringify({ name: `${tag}${who}`, ...(age === undefined ? {} : { age }) }) });
    return { status: r.status, body: (await r.json()) as Json };
  };
  const kept = async (who: string) => { const u = await prisma.user.findFirst({ where: { appleSub: `dev-${tag}${who}` } }); return u && [u.ageHow, !!u.ageAt]; };
  try {
    // Apple, or they, say younger: nothing is made.
    const no = await signIn("kid", { over16: false, how: "apple" });
    assert.deepEqual([no.status, no.body.code], [403, "too-young"]);
    assert.match(no.body.error, /16 and over/);
    assert.equal(await kept("kid"), null);

    assert.equal((await signIn("a", { over16: true, how: "said" })).status, 200);
    assert.deepEqual(await kept("a"), ["said", true]);
    // Apple's answer replaces their word, and their word never replaces Apple's.
    await signIn("a", { over16: true, how: "apple" });
    await signIn("a", { over16: true, how: "said" });
    assert.deepEqual(await kept("a"), ["apple", true]);

    // An older app, or something odd, says nothing: it works, and nothing is written down.
    assert.equal((await signIn("old")).status, 200);
    assert.equal((await signIn("odd", { over16: "maybe" })).status, 200);
    assert.deepEqual([await kept("old"), await kept("odd")], [[null, false], [null, false]]);

    // Somebody who already has an account isn't locked out of it, and isn't written down as 16.
    assert.equal((await signIn("old", { over16: false, how: "apple" })).status, 200);
    assert.deepEqual(await kept("old"), [null, false]);

    // Their copy of their data says what we keep. Nothing in it is an age.
    const { token } = (await signIn("a")).body;
    const mine = (await (await fetch(`${base}/me/export`, { headers: { authorization: `Bearer ${token}` } })).json()) as Json;
    assert.equal(mine.profile.over16.how, "apple");
  } finally {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.user.deleteMany({ where: { appleSub: { startsWith: `dev-${tag}` } } });
    await prisma.$disconnect();
  }
});
