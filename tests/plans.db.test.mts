import assert from "node:assert/strict";
import test from "node:test";

// A plan the way a table uses it, over the real routes: the owner on Pro, a friend on Chili, a guest with only a browser.
const skip = !process.env.DATABASE_URL;
type Json = Record<string, any>;
const soon = () => new Date(Date.now() + 5 * 3_600_000).toISOString();
const where = { kind: "restaurant", city: "Dubai", area: "Jumeirah", lat: 25.2, lng: 55.25, radius: 2000 };
const pick = (key: string, over: Json = {}) => ({ key, name: `Place ${key}`, kind: "restaurant", cuisine: "Indian", area: "Jumeirah", lat: 25.2, lng: 55.25, why: "Two of you are up for Indian", ...over });

async function setup() {
  const { prisma } = await import("../server/src/prisma.ts");
  const { plansRouter, planPagesRouter } = await import("../server/src/routes/plans.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const { default: cookies } = await import("cookie-parser");
  const app = express();
  app.use(express.json(), cookies());
  app.use("/native", plansRouter);
  app.use("/", planPagesRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const tag = `plan-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  const join = async (name: string, pro = false) => {
    const user = await prisma.user.create({ data: { email: `${tag}-${name.replace(/\W/g, "")}@example.com`, displayName: name, ...(pro ? { proUntil: new Date(Date.now() + 86_400_000) } : {}) } });
    const token = signToken({ userId: user.id, email: user.email! });
    const call = async (method: string, path: string, body?: unknown, expected = 200): Promise<Json> => {
      const res = await fetch(`${base}/native${path}`, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
      const text = await res.text();
      assert.equal(res.status, expected, `${method} ${path}: ${res.status} ${text}`);
      return JSON.parse(text);
    };
    return { id: user.id, call };
  };
  /** Someone with only a browser: keeps the cookie it's given. */
  const guest = (token: string) => {
    let cookie = "";
    return {
      post: async (path: string, body: unknown, expected = 200) => {
        const res = await fetch(`${base}/plan/${token}${path}`, { method: "POST", headers: { "content-type": "application/json", cookie }, body: JSON.stringify(body) });
        assert.equal(res.status, expected, await res.clone().text());
        const set = res.headers.get("set-cookie");
        if (set) { assert.match(set, /HttpOnly/); cookie = set.split(";")[0]; }
      },
      page: async (expected = 200) => { const res = await fetch(`${base}/plan/${token}`, { headers: { cookie } }); assert.equal(res.status, expected); return res.text(); },
    };
  };
  const done = async () => {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
  };
  return { prisma, join, guest, done };
}

test.after(async () => { if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect(); });

test("only Pro makes a plan; answering one is free, in the app and on the web", { skip }, async () => {
  const t = await setup();
  try {
    const a = await t.join("Aditya Vaidya", true), b = await t.join("Anousha Rao");
    assert.equal((await b.call("POST", "/plans", { ...where, when: soon() }, 402)).code, "pro");
    const p = await a.call("POST", "/plans", { ...where, when: soon(), budget: 3, tz: "Asia/Dubai" });
    assert.equal(p.mine, true);
    assert.equal(p.voices.length, 1);
    assert.equal(p.tz, "Asia/Dubai");

    const joined = await b.call("POST", `/plans/join/${p.token}`, { voice: { diet: ["no-pork"], up: ["Indian"], skip: ["Seafood"], budget: 2 } });
    assert.equal(joined.mine, false);
    assert.equal(joined.table, undefined);
    const g = t.guest(p.token);
    assert.match(await g.page(), /Your first name/);
    await g.post("/vote", { keys: ["x"] }, 404);
    await g.post("/voice", { name: "Priya <b>", diet: ["vegetarian"], up: ["Indian"], skip: [], budget: 0 });

    const mine = await a.call("GET", `/plans/${p.id}`);
    assert.deepEqual(mine.table, { diet: ["no-pork", "vegetarian"], up: ["Indian"], skip: ["Seafood"], budget: 2 });
    assert.equal(mine.voices.find((v: Json) => v.name === "Anousha Rao").userId, b.id);
    const seenByB = await b.call("GET", `/plans/${p.id}`);
    const others = seenByB.voices.filter((v: Json) => !v.me);
    assert.equal(others.length, 2);
    for (const v of others) for (const k of ["diet", "up", "skip", "budget"]) assert.equal(k in v, false, `${k} leaks`);
    assert.equal(seenByB.voices.find((v: Json) => v.me).diet[0], "no-pork");

    // Places, votes, and a Google line that's never kept.
    await a.call("PUT", `/plans/${p.id}/picks`, { picks: [pick("1", { vote: { kind: "guide", line: "In the MICHELIN Guide", url: "https://guide.michelin.com/x" } }), pick("2", { vote: { kind: "crowd", line: "4.6 on Google" } }), pick("3")] });
    await g.post("/vote", { keys: ["1", "nope"] });
    await b.call("POST", `/plans/${p.id}/vote`, { keys: ["1", "2"] });
    let now = await a.call("GET", `/plans/${p.id}`);
    assert.deepEqual(now.picks.map((k: Json) => k.votes.length), [2, 1, 0]);
    assert.equal(now.picks[1].vote, undefined);
    assert.equal(now.staleSince, null);
    const html = await g.page();
    assert.ok(html.includes("Priya &lt;b&gt;".split(" ")[0]) && !html.includes("Priya <b>"));
    assert.ok(!html.includes("No pork</span></label><input") && !/Anousha[^<]*pork/i.test(html));

    // An empty vote takes it back.
    await b.call("POST", `/plans/${p.id}/vote`, { keys: [] });
    assert.deepEqual((await a.call("GET", `/plans/${p.id}`)).picks.map((k: Json) => k.votes.length), [1, 0, 0]);
    await b.call("POST", `/plans/${p.id}/vote`, { keys: ["1", "2"] });

    // Someone answers after the places were picked: the owner is told they may be out of date.
    await b.call("POST", `/plans/join/${p.token}`, { voice: { diet: [], up: ["Thai"], skip: [], budget: 0 } });
    assert.ok((await a.call("GET", `/plans/${p.id}`)).staleSince);
    // New places: votes for one that dropped out go, the rest stay.
    now = await a.call("PUT", `/plans/${p.id}/picks`, { picks: [pick("1"), pick("4")] });
    assert.deepEqual(now.picks.map((k: Json) => k.votes.length), [2, 0]);
    await a.call("POST", `/plans/${p.id}/decide`, { key: "2" }, 400);
    assert.equal((await a.call("POST", `/plans/${p.id}/decide`, { key: "1" })).chosen, "1");
    assert.match(await g.page(), /It&#39;s Place 1|It's Place 1/);
    assert.equal((await a.call("PATCH", `/plans/${p.id}`, { area: "Marina" })).radius, 2000);
    assert.equal((await a.call("PATCH", `/plans/${p.id}`, { area: "Marina" })).budget, 3);
  } finally { await t.done(); }
});

test("nobody else gets in: not a stranger by id, not a blocked person, not after it's over", { skip }, async () => {
  const t = await setup();
  try {
    const a = await t.join("Owner", true), b = await t.join("Friend"), c = await t.join("Blocked");
    const p = await a.call("POST", "/plans", { ...where, when: soon() });
    await b.call("GET", `/plans/${p.id}`, undefined, 404);
    await b.call("POST", `/plans/join/${p.token}`, {});
    await b.call("POST", `/plans/${p.id}/decide`, { key: null }, 404);
    await b.call("PATCH", `/plans/${p.id}`, { area: "x" }, 404);
    await b.call("PUT", `/plans/${p.id}/picks`, { picks: [pick("1")] }, 404);
    await b.call("DELETE", `/plans/${p.id}`);
    assert.equal((await a.call("GET", "/plans")).plans.length, 1);
    await t.prisma.blockedUser.create({ data: { blockerId: a.id, blockedId: c.id } });
    await c.call("POST", `/plans/join/${p.token}`, {}, 404);
    await t.prisma.plan.update({ where: { id: p.id }, data: { at: new Date(Date.now() - 3 * 86_400_000) } });
    await t.guest(p.token).page(404);
    assert.equal((await b.call("GET", "/plans")).plans.length, 0);
  } finally { await t.done(); }
});

test("a full table says so, and deleting the account takes its plans", { skip }, async () => {
  const t = await setup();
  try {
    const a = await t.join("Owner", true);
    const p = await a.call("POST", "/plans", { ...where, when: soon() });
    for (let i = 0; i < 11; i++) await t.guest(p.token).post("/voice", { name: `G${i}` });
    await t.guest(p.token).post("/voice", { name: "Late" }, 400);
    await t.prisma.user.delete({ where: { id: a.id } });
    assert.equal(await t.prisma.planVoice.count({ where: { planId: p.id } }), 0);
  } finally { await t.done(); }
});
