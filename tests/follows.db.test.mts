import assert from "node:assert/strict";
import test from "node:test";

// Following the way Instagram does it, over the real routes, with today's apps alongside.
const skip = !process.env.DATABASE_URL;
type Json = Record<string, any>;

async function world() {
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { followsRouter } = await import("../server/src/routes/follows.ts");
  const { peopleRouter } = await import("../server/src/routes/people.ts");
  const { visitsSocialRouter } = await import("../server/src/routes/visitsSocial.ts");
  const { pagesRouter } = await import("../server/src/routes/pages.ts");
  const { publicApiRouter } = await import("../server/src/routes/publicPages.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  for (const r of [nativeRouter, followsRouter, peopleRouter, visitsSocialRouter, publicApiRouter]) app.use("/native", r);
  app.use(pagesRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/native`;
  const tag = `follow-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  /** account: what they chose; leave it out for someone on today's app. */
  const join = async (name: string, account?: "public" | "private") => {
    const user = await prisma.user.create({ data: { email: `${tag}-${name}@example.com`, displayName: name, username: `${name.toLowerCase()}_${tag.slice(-5)}` } });
    const token = signToken({ userId: user.id, email: user.email });
    const call = async (method: string, path: string, body?: unknown, expected = 200): Promise<Json> => {
      const res = await fetch(base + path, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
      const text = await res.text();
      assert.equal(res.status, expected, `${name} ${method} ${path}: ${res.status} ${text}`);
      return text ? JSON.parse(text) : {};
    };
    if (account) await call("PATCH", "/me", { account });
    const log = (n: string, over: Json = {}) => call("PUT", `/visits/${tag}-${name}-${n}`, {
      place: { key: n, name: `Place ${n}`, experience: "restaurant", cuisine: "Thai", city: "Dubai", country: "AE", lat: 25.2, lng: 55.25, applePlaceId: n },
      visitDate: "2026-12-13T09:00:00.000Z", verdict: 5, note: "so good", withNames: ["Sam"], answers: { cost: "AED 300" }, ...over,
    });
    const see = (o: { id: string }) => call("GET", `/people/${o.id}`);
    const old = async () => { const f = await call("GET", "/friends"); return { friends: ids(f.friends), incoming: ids(f.incoming), outgoing: ids(f.outgoing) }; };
    return { id: user.id, name, call, log, see, old, follow: (o: { id: string }) => call("POST", `/follow/${o.id}`) };
  };
  const done = async () => {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
  };
  return { prisma, join, done, web: async (path: string) => { const r = await fetch(base.replace(/\/native$/, "") + path); return { status: r.status, text: await r.text() }; } };
}
const ids = (l: Json[]) => l.map((p) => p.id);
const each = (name: string, run: (w: Awaited<ReturnType<typeof world>>) => Promise<void>) =>
  test(name, { skip }, async () => { const w = await world(); try { await run(w); } finally { await w.done(); } });
test.after(async () => { if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect(); });

/** Nothing anywhere in the answer says which day. Our own ids start with the moment they were made, so none of a visit's may show. */
const noDay = (o: unknown) => {
  const t = JSON.stringify(o);
  for (const m of t.matchAll(/"(visitId|key|nextBefore)":"([^"]+)"/g)) assert.ok(!/^c[a-z0-9]{24}$/.test(m[2]) && !/^\d{4}-/.test(m[2]), `${m[1]} says when: ${m[2]}`);
  assert.ok(!/2026-12-(?!01T00:00:00)\d\d/.test(t), `a day leaked: ${t}`);
};

each("today's app: strangers see nothing, whoever they ask through", async ({ join }) => {
  const a = await join("Ann"), b = await join("Ben", "public");
  await a.log("p1");
  const page = await b.see(a);
  assert.deepEqual([page.sees, page.sharing, page.spots, page.visits, page.followerCount], ["none", false, undefined, undefined, undefined]);
  const id = (await a.call("GET", "/visits")).visits[0].id;
  await b.call("GET", `/people/${a.id}/visits/${id}`, undefined, 404);
  await b.call("GET", `/visits/${id}/comments`, undefined, 404);
  await b.call("POST", `/visits/${id}/chili`, {}, 404);
  assert.equal((await b.call("GET", `/people/${a.id}/followers`)).hidden, true);
  assert.equal((await a.call("GET", "/me")).user.account, null);
});

each("the old Public switch never opens an account to strangers", async ({ join }) => {
  const a = await join("Ann"), b = await join("Ben", "public");
  await a.log("p1");
  await a.call("PATCH", "/me", { publicProfile: true });
  assert.equal((await b.see(a)).sees, "none");
});

each("following someone who hasn't chosen is a friend request their app understands", async ({ join }) => {
  const a = await join("Ann"), b = await join("Ben", "public");
  assert.deepEqual(await b.follow(a), { status: "requested", friendsWhenAccepted: true });
  assert.deepEqual((await a.old()).incoming, [b.id]);
  await a.call("POST", `/friends/${b.id}/accept`, {}, 204);
  assert.deepEqual((await a.old()).friends, [b.id]);
  assert.equal((await b.see(a)).relation.friends, true);
  // One of them stops: the person who only knows friends is never left with a follower they can't see.
  await b.call("DELETE", `/followers/${a.id}`, undefined, 204);
  assert.deepEqual((await b.see(a)).relation, { youFollow: "none", followsYou: "none", friends: false });
});

each("a public account: anyone sees it by month, without money or company", async ({ join }) => {
  const a = await join("Ann", "public"), b = await join("Ben", "private");
  await a.log("p1"); await a.log("secret", { justMe: true });
  await a.call("PATCH", "/me", { shareCompany: true, shareSpend: true });
  const page = await b.see(a);
  assert.deepEqual([page.sees, page.spots, page.visits.length, page.visits[0].month], ["anyone", 1, 1, "2026-12"]);
  noDay(page);
  const take = await b.call("GET", `/people/${a.id}/visits/${page.visits[0].visitId}`);
  assert.deepEqual([take.visit.month, take.visit.note, take.visit.withNames, take.visit.spend], ["2026-12", "so good", undefined, undefined]);
  noDay(take);
  await b.call("POST", `/visits/${page.visits[0].visitId}/comments`, { text: "Yum" }, 201);
  noDay((await b.call("GET", `/visits/${page.visits[0].visitId}/comments`)).comments);

  assert.equal((await b.follow(a)).status, "following");
  noDay((await b.see(a)).visits);
  const feed = await b.call("GET", "/feed?following=1");
  assert.equal(feed.items.length, 1);
  noDay(feed.items);
  noDay(feed);
  // The unreadable id works for liking and reporting, and a like taken back is gone.
  assert.equal((await b.call("POST", `/visits/${feed.items[0].visitId}/chili`, {})).chilis, 1);
  assert.equal((await b.call("DELETE", `/visits/${feed.items[0].visitId}/chili`)).chilis, 0);
  // Today's feed is friends only, and today's lists don't change.
  assert.equal((await b.call("GET", "/feed")).items.length, 0);
  assert.deepEqual(await a.old(), { friends: [], incoming: [], outgoing: [] });

  // Following back makes friends, everywhere, and friends get the day and what's shared.
  // (Ben is private, so that needs his yes.)
  assert.equal((await a.follow(b)).status, "requested");
  assert.equal((await b.call("POST", `/followers/${a.id}/accept`)).status, "friends");
  assert.deepEqual((await a.old()).friends, [b.id]);
  const friend = await b.call("GET", `/people/${a.id}/visits/${page.visits[0].visitId}`);
  assert.deepEqual([friend.sees, friend.visit.withNames, friend.visit.spend, friend.visit.visitDate.slice(0, 10)], ["friend", ["Sam"], "AED 300", "2026-12-13"]);
});

each("a private account: numbers only until they say yes, and yes is one way", async ({ join }) => {
  const a = await join("Ann", "private"), b = await join("Ben", "public");
  await a.log("p1");
  assert.deepEqual(await b.follow(a), { status: "requested" });
  assert.equal((await b.follow(a)).status, "requested");
  let page = await b.see(a);
  assert.deepEqual([page.sees, page.sharing, page.spots, page.followerCount, page.visits], ["none", false, 1, 0, undefined]);
  assert.equal((await b.call("GET", `/people/${a.id}/followers`)).hidden, true);
  assert.deepEqual(ids((await a.call("GET", "/follow-requests")).people), [b.id]);
  assert.deepEqual((await a.call("GET", "/activity?follows=1")).items.map((i: Json) => i.kind), ["followRequest"]);
  assert.deepEqual((await a.call("GET", "/activity")).items, []);
  assert.equal((await a.call("POST", `/followers/${b.id}/accept`)).status, "following");
  page = await b.see(a);
  assert.deepEqual([page.sees, page.relation.friends, page.visits.length], ["follower", false, 1]);
  assert.equal((await a.see(b)).relation.youFollow, "none");
  assert.deepEqual(ids((await b.call("GET", `/people/${a.id}/followers`)).people), [b.id]);
  // Removed: the visits close again.
  await a.call("DELETE", `/followers/${b.id}`, undefined, 204);
  assert.equal((await b.see(a)).sees, "none");
  // Said no: they can ask again.
  await b.follow(a);
  await a.call("DELETE", `/followers/${b.id}`, undefined, 204);
  await a.call("POST", `/followers/${b.id}/accept`, {}, 404);
  assert.equal((await b.follow(a)).status, "requested");
});

each("a long feed goes on to its end without saying when", async ({ join }) => {
  const a = await join("Ann", "public"), b = await join("Ben", "public");
  for (let i = 0; i < 45; i++) await a.log(`q${i}`);
  await b.follow(a);
  const first = await b.call("GET", "/feed?following=1");
  assert.equal(first.items.length, 40);
  noDay(first);
  const rest = await b.call("GET", `/feed?following=1&before=${encodeURIComponent(first.nextBefore)}`);
  assert.deepEqual([rest.items.length, rest.nextBefore], [5, null]);
  assert.equal(new Set([...first.items, ...rest.items].map((i: Json) => i.visitId)).size, 45);
});

each("switched off in Railway, every account is friends only again", async ({ join }) => {
  const { env } = await import("../server/src/env.ts");
  const a = await join("Ann", "public"), b = await join("Ben", "public");
  await a.log("p1"); await b.follow(a);
  env.follows = false;
  try {
    assert.deepEqual([(await b.see(a)).sees, (await b.call("GET", "/feed?following=1")).items.length, (await b.call("GET", "/me")).user.follows], ["none", 0, false]);
  } finally { env.follows = true; }
  assert.equal((await b.see(a)).sees, "follower");
});

each("reporting a stranger's visit by its unreadable id reaches the editors as the real one", async ({ join, prisma }) => {
  const a = await join("Ann", "public"), b = await join("Ben", "public");
  await a.log("p1");
  const visitId = (await b.see(a)).visits[0].visitId, real = (await a.call("GET", "/visits")).visits[0].id;
  assert.notEqual(visitId, real);
  await b.call("POST", "/reports", { visitId, reason: "spam" }, 201);
  assert.equal(await prisma.contentReport.count({ where: { visitId: real, reportedUserId: a.id } }), 1);
  await prisma.contentReport.deleteMany({ where: { visitId: real } });
});

each("friends: one stops, the other goes on", async ({ join }) => {
  const a = await join("Ann", "private"), b = await join("Ben", "private");
  await a.follow(b); await b.call("POST", `/followers/${a.id}/accept`);
  await b.follow(a); assert.equal((await a.call("POST", `/followers/${b.id}/accept`)).status, "friends");
  await a.call("DELETE", `/follow/${b.id}`, undefined, 204);
  assert.deepEqual((await a.see(b)).relation, { youFollow: "none", followsYou: "following", friends: false });
  assert.deepEqual((await a.old()).friends, []);
  assert.equal((await b.see(a)).sees, "follower");
});

each("going public lets everyone waiting in; going private keeps followers", async ({ join }) => {
  const a = await join("Ann", "private"), b = await join("Ben", "public"), c = await join("Cat"), d = await join("Dan", "public");
  await a.log("p1");
  await b.follow(a);
  await c.call("POST", `/friends/${a.id}/request`);   // today's app
  await a.call("PATCH", "/me", { account: "public" });
  assert.deepEqual((await a.call("GET", "/follow-requests")).people, []);
  const me = (await a.call("GET", "/me")).user;
  assert.deepEqual([me.account, me.followerCount, me.followingCount], ["public", 2, 0]);
  await a.call("PATCH", "/me", { account: "private" });
  assert.equal((await b.see(a)).sees, "follower");
  assert.equal((await d.see(a)).sees, "none");
  assert.equal((await d.follow(a)).status, "requested");
});

each("an older app choosing Private closes a public account", async ({ join }) => {
  const a = await join("Ann", "public"), b = await join("Ben", "public");
  await a.call("PATCH", "/me", { publicProfile: false });
  const page = await b.see(a);
  assert.deepEqual([page.account, page.sees], ["private", "none"]);
});

each("block: gone both ways, likes and comments too, and unblocking brings no follow back", async ({ join }) => {
  const a = await join("Ann", "public"), b = await join("Ben", "public");
  await a.log("p1");
  await b.follow(a); await a.follow(b);
  const visit = (await b.see(a)).visits[0].visitId;
  await b.call("POST", `/visits/${visit}/chili`, {});
  await b.call("POST", `/visits/${visit}/comments`, { text: "Yum" }, 201);
  await a.call("POST", `/blocks/${b.id}`, {}, 204);
  await b.call("GET", `/people/${a.id}`, undefined, 404);
  await a.call("GET", `/people/${b.id}`, undefined, 404);
  await b.call("POST", `/follow/${a.id}`, {}, 404);
  await a.call("DELETE", `/blocks/${b.id}`, undefined, 204);
  const page = await a.see(b);
  assert.deepEqual(page.relation, { youFollow: "none", followsYou: "none", friends: false });
  assert.deepEqual((await a.call("GET", `/visits/${visit}/comments`)).comments, []);
  assert.deepEqual((await a.call("GET", `/visits/${visit}/chilis`)).people, []);
});

each("both tapping Follow at once ends as friends, once", async ({ join, prisma }) => {
  for (let i = 0; i < 5; i++) {
    const a = await join(`A${i}`, "public"), b = await join(`B${i}`, "public");
    await Promise.all([a.follow(b), b.follow(a), a.follow(b), b.follow(a)]);
    assert.equal(await prisma.friendship.count({ where: { OR: [{ requesterId: a.id }, { addresseeId: a.id }] } }), 1);
    assert.equal(await prisma.follow.count({ where: { OR: [{ followerId: a.id }, { followeeId: a.id }] } }), 0);
  }
});

each("a banned account and a hidden one show nothing to strangers", async ({ join, prisma }) => {
  const a = await join("Ann", "public"), b = await join("Ben", "public");
  await a.log("p1");
  await a.call("PATCH", "/me", { shareVisits: false });
  assert.deepEqual([(await b.see(a)).sharing, (await b.see(a)).spots], [false, null]);
  await prisma.user.update({ where: { id: a.id }, data: { bannedAt: new Date() } });
  await b.call("GET", `/people/${a.id}`, undefined, 404);
});

each("somebody you only follow can be muted, a stranger can't", async ({ join }) => {
  const a = await join("Ann", "public"), b = await join("Ben", "public");
  await a.log("p1");
  await b.call("PUT", `/friends/${a.id}/mute`, {}, 404);
  await b.follow(a);
  assert.equal((await b.call("GET", "/feed?following=1")).items.length, 1);
  await b.call("PUT", `/friends/${a.id}/mute`, {});
  assert.equal((await b.see(a)).muted, true);
  assert.equal((await b.call("GET", "/feed?following=1")).items.length, 0);
});

each("a new follower in Activity says whether you follow them back", async ({ join }) => {
  const a = await join("Ann", "public"), b = await join("Ben", "public");
  await b.follow(a);
  const news = (await a.call("GET", "/activity?follows=1")).items.find((i: Json) => i.kind === "followed");
  assert.deepEqual(news.relation, { youFollow: "none", followsYou: "following", friends: false });
});

each("the pulse beats for a request, a yes and a new follower", async ({ join }) => {
  const a = await join("Ana", "private"), b = await join("Ben", "public"), c = await join("Cara", "public");
  let last = (await a.call("GET", "/pulse")).stamp;
  const changed = async (what: string, yes = true) => { const now = (await a.call("GET", "/pulse")).stamp; assert.equal(now !== last, yes, what); last = now; };
  await changed("nothing", false);
  await b.follow(a); await changed("asked");
  const bens = (await b.call("GET", "/pulse")).stamp;
  await a.call("POST", `/followers/${b.id}/accept`);
  await changed("your own yes: a reload would take Follow back away", false);
  assert.notEqual((await b.call("GET", "/pulse")).stamp, bens, "they hear the yes");
  await b.follow(c); await changed("someone else's", false);
  await b.call("DELETE", `/follow/${a.id}`, undefined, 204).catch(() => {}); await changed("stopped following");
});

each("the best-spots page closes with a private account and with visits hidden, like one that was never there", async ({ prisma, join, web }) => {
  const a = await join("Ana", "public");
  await a.log("hidden-gem");
  await a.call("PATCH", "/me", { publicList: true });
  const code = (await prisma.user.findUniqueOrThrow({ where: { id: a.id } })).friendCode ?? (await prisma.user.update({ where: { id: a.id }, data: { inviteCode: `ZZ${Date.now().toString(36).toUpperCase()}` } })).inviteCode;
  const open = await web(`/u/${code}`), never = await web("/u/NOBODYHERE");
  assert.equal(open.status, 200); assert.match(open.text, /hidden-gem/);
  assert.equal(never.status, 404);
  await a.call("PATCH", "/me", { account: "private" });
  assert.deepEqual(await web(`/u/${code}`), never, "private");
  await a.call("PATCH", "/me", { account: "public" });
  await a.call("PATCH", "/me", { shareVisits: false });
  assert.deepEqual(await web(`/u/${code}`), never, "visits hidden");
  await a.call("PATCH", "/me", { shareVisits: true });
  assert.equal((await web(`/u/${code}`)).status, 200, "open again");
});

each("loved on Chili takes three people, and nobody private or hidden is one of them", async ({ join }) => {
  const key = `loved-${Date.now()}`, people = [];
  for (const [n, account] of [["Ana", "public"], ["Ben", undefined], ["Cara", "private"], ["Dev", "public"], ["Ema", "public"]] as const) { const p = await join(n, account); await p.log(key); people.push(p); }
  const [ana, , , dev, ema] = people;
  await dev.call("PATCH", "/me", { shareVisits: false });
  const three = await ana.call("GET", `/places/loved?key=${key}`);
  assert.deepEqual([three.loved, three.obsessed], [true, 3]);
  await ema.call("PATCH", "/me", { account: "private" });
  const two = await ana.call("GET", `/places/loved?key=${key}`);
  assert.deepEqual([two.loved, two.obsessed, two.url], [false, 0, null], "two people is nobody's business");
});

each("going private always works; only going public is limited", async ({ join }) => {
  const a = await join("Ana");
  for (let i = 0; i < 10; i++) {
    await a.call("PATCH", "/me", { account: "public" });
    await a.call("PATCH", "/me", { account: "private" });
  }
  await a.call("PATCH", "/me", { account: "public" }, 429);
  assert.equal((await a.call("GET", "/me")).user.account, "private", "refused, so still closed");

  const b = await join("Ben");
  for (let i = 0; i < 9; i++) { await b.call("PATCH", "/me", { account: "public" }); await b.call("PATCH", "/me", { account: "private" }); }
  await b.call("PATCH", "/me", { account: "public" });
  assert.equal((await b.call("PATCH", "/me", { account: "private" })).user.account, "private", "the tenth opening can be closed again");
});
