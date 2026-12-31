import assert from "node:assert/strict";
import test from "node:test";

// Reports and bans, over the real routes. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
const EDITOR = "editor-reports-bans@example.com";
process.env.ADMIN_EMAILS = [process.env.ADMIN_EMAILS, EDITOR].filter(Boolean).join(",");
type Json = Record<string, any>;

async function table() {
  const { prisma } = await import("../server/src/prisma.ts");
  const routers = await Promise.all([
    import("../server/src/routes/admin.ts").then((m) => m.adminRouter),
    import("../server/src/routes/chats.ts").then((m) => m.chatsRouter),
    import("../server/src/routes/visitsSocial.ts").then((m) => m.visitsSocialRouter),
    import("../server/src/routes/crews.ts").then((m) => m.crewsRouter),
    import("../server/src/routes/people.ts").then((m) => m.peopleRouter),
    import("../server/src/routes/native.ts").then((m) => m.nativeRouter),
  ]);
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const { catchAsyncErrors } = await import("../server/src/lib/asyncErrors.ts");
  const app = express();
  app.use(express.json());
  for (const r of routers) app.use("/api/native", r);
  catchAsyncErrors(app);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/api/native`;
  const tag = `ban-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  await prisma.user.deleteMany({ where: { email: EDITOR } });
  const join = async (name: string, email = `${tag}-${name}@example.com`) => {
    const user = await prisma.user.create({ data: { email, displayName: name, shareVisits: true, friendCode: `${name}${Math.random().toString(36).slice(2, 8)}`.toUpperCase() } });
    const token = signToken({ userId: user.id, email });
    const raw = async (method: string, path: string, body?: unknown): Promise<{ status: number; body: Json }> => {
      const res = await fetch(base + path, {
        method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json", "x-store-country": "SGP", "x-time-zone": "Asia/Singapore" },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
      const text = await res.text();
      return { status: res.status, body: text ? JSON.parse(text) : {} };
    };
    const call = async (method: string, path: string, body?: unknown) => {
      const r = await raw(method, path, body);
      assert.ok(r.status < 300, `${method} ${path}: ${r.status} ${JSON.stringify(r.body)}`);
      return r.body;
    };
    return { id: user.id, name, call, raw };
  };
  type Someone = Awaited<ReturnType<typeof join>>;
  const befriend = (a: Someone, b: Someone) => prisma.friendship.create({ data: { requesterId: a.id, addresseeId: b.id, status: "accepted" } });
  const visit = (a: Someone, name: string) => a.call("PUT", `/visits/${tag}-${name.replace(/\W/g, "")}`, {
    place: { key: `${tag}-${name}`, name, lat: 1.3, lng: 103.8, city: "Singapore", country: "SG", experience: "restaurant", applePlaceId: `${tag}-${name}` },
    visitDate: new Date().toISOString(), verdict: 4, vibes: [], answers: {}, withNames: [],
  });
  const done = async () => {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.contentReport.deleteMany({ where: { OR: [{ commentText: { startsWith: tag } }, { reportedUser: { email: { startsWith: tag } } }, { details: { startsWith: tag } }] } });
    await prisma.crew.deleteMany({ where: { name: tag } });
    await prisma.user.deleteMany({ where: { OR: [{ email: { startsWith: tag } }, { email: EDITOR }] } });
  };
  return { prisma, join, befriend, visit, done, tag };
}
const names = (r: Json) => JSON.stringify(r);

test.after(async () => {
  if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect();
});

test("a ban cuts someone off from everyone, and leaves them their own diary, export and Delete account", { skip }, async () => {
  const t = await table();
  try {
    const editor = await t.join("Ed", EDITOR), bad = await t.join("Bram"), pal = await t.join("Pia"), other = await t.join("Olu");
    await t.befriend(bad, pal); await t.befriend(pal, other);
    await t.visit(bad, "Bram Bar"); await t.visit(pal, "Pia Place");
    const crew = await pal.call("POST", "/crews", { name: t.tag, memberIds: [bad.id] });
    assert.match(names(await pal.call("GET", "/feed")), /Bram Bar/);
    assert.match(names(await bad.call("GET", "/feed")), /Pia Place/);
    await bad.call("GET", "/me");   // their standing is in the server's memory now

    assert.equal((await editor.call("POST", `/admin/users/${bad.id}/ban`)).banned, true);

    // Neither side sees the other, from the next tap.
    assert.doesNotMatch(names(await pal.call("GET", "/feed")), /Bram/);
    assert.doesNotMatch(names(await pal.call("GET", "/friends")), /Bram/);
    assert.doesNotMatch(names(await pal.call("GET", "/crews")), /Bram/);
    assert.doesNotMatch(names(await bad.call("GET", "/feed")), /Pia/);
    assert.doesNotMatch(names(await bad.call("GET", "/friends")), /Pia/);
    assert.equal((await bad.raw("GET", `/avatar/${pal.id}`)).status, 404);

    // Nothing of theirs reaches anybody.
    const pias = await t.prisma.visitEntry.findFirstOrThrow({ where: { userId: pal.id } });
    for (const [m, p, b] of [
      ["POST", `/visits/${pias.id}/comments`, { text: "hello" }], ["POST", "/crews", { name: t.tag, memberIds: [], link: true }],
      ["POST", "/friends/invite", { code: "MAYA4821" }], ["POST", `/crews/${crew.id}/list`, { placeKey: "x", place: {} }],
      ["DELETE", `/crews/${crew.id}/link`, undefined], ["POST", `/chats/with/${pal.id}/messages`, { id: "abcdef123", text: "hi" }],
    ] as const) {
      const r = await bad.raw(m, p, b);
      assert.deepEqual([r.status, r.body.code], [403, "banned"], `${m} ${p}`);
    }

    // Someone else can still join the crew they're in.
    assert.equal((await pal.call("PUT", `/crews/${crew.id}`, { addIds: [other.id] })).added, 1);
    // And the turn never waits for them.
    for (let i = 0; i < 4; i++) {
      const showing = (await pal.call("GET", `/crews/${crew.id}`)).nextPicker;
      assert.notEqual(showing.id, bad.id);
      const next = (await pal.call("POST", `/crews/${crew.id}/picked`, { was: showing.id })).nextPicker;
      assert.ok(next.id !== bad.id && next.id !== showing.id);
    }

    // They're told why, in the app, until they've read it. Nobody else can mark it read.
    const { notices } = (await bad.call("GET", "/me")).user;
    assert.equal(notices.length, 1);
    assert.match(notices[0].title, /can't share/);
    assert.match(notices[0].text, /Your own places are still yours[\s\S]+tell us why/);
    await pal.call("POST", `/me/notices/${notices[0].id}/seen`);
    assert.equal((await bad.call("GET", "/me")).user.notices.length, 1);
    await bad.call("POST", `/me/notices/${notices[0].id}/seen`);
    assert.equal((await bad.call("GET", "/me")).user.notices.length, 0);

    // Their own things still work.
    await t.visit(bad, "Quiet Corner");
    assert.match(names(await bad.call("GET", "/me/export")), /Quiet Corner/);
    assert.match(names(await bad.call("GET", "/me/export")), /Bram Bar/);

    // Lifted: everything is as it was.
    await editor.call("DELETE", `/admin/users/${bad.id}/ban`);
    assert.match(names(await pal.call("GET", "/friends")), /Bram/);
    assert.match(names(await bad.call("GET", "/feed")), /Pia Place/);

    await editor.call("POST", `/admin/users/${bad.id}/ban`, { tell: false });
    assert.equal((await bad.call("GET", "/me")).user.notices.length, 0, "told, though the editor said not to");
    assert.equal((await bad.raw("DELETE", "/me")).status < 300, true);
    assert.equal(await t.prisma.user.count({ where: { id: bad.id } }), 0);
  } finally { await t.done(); }
});

test("a report outlives whoever made it, without their name", { skip }, async () => {
  const t = await table();
  try {
    const editor = await t.join("Ed", EDITOR), bad = await t.join("Bram"), pal = await t.join("Pia"), other = await t.join("Olu");
    await t.befriend(bad, pal); await t.befriend(bad, other); await t.befriend(pal, other);
    await t.visit(other, "Olu Oven");
    const v = await t.prisma.visitEntry.findFirstOrThrow({ where: { userId: other.id } });
    const comment = await t.prisma.visitComment.create({ data: { visitId: v.id, userId: bad.id, text: `${t.tag} nasty` } });

    await pal.call("POST", "/reports", { commentId: comment.id, reason: "harassment", details: `${t.tag} he does this a lot` });
    // Said twice by one person is one report.
    await pal.call("POST", "/reports", { commentId: comment.id, reason: "harassment" });
    assert.equal(await t.prisma.contentReport.count({ where: { commentId: comment.id } }), 1);
    // Unless it's worse than they first said.
    await pal.call("POST", "/reports", { commentId: comment.id, reason: "illegal" });
    const mine = async () => ((await editor.call("GET", "/admin/reports")).reports as Json[]).filter((r) => r.reportedUser?.id === bad.id);
    assert.deepEqual((await mine()).map((r) => [r.reason, r.reporters]), [["illegal", 1]]);

    // The editor sees who said so. The person reported can't get at it, and nobody else can open the list.
    assert.match((await mine())[0].details, /he does this a lot · Reported by Pia$/);
    for (const someone of [bad, other]) assert.equal((await someone.raw("GET", "/admin/reports")).status, 403);

    await pal.call("DELETE", "/me");
    const kept = await t.prisma.contentReport.findFirstOrThrow({ where: { commentId: comment.id } });
    assert.deepEqual([kept.reporterId, kept.status, kept.details], [null, "open", `${t.tag} he does this a lot`]);
    const [row] = await mine();
    assert.equal(row.commentText, `${t.tag} nasty`);
    assert.match(row.details, /Reported by someone who has left Chili$/);

    // Dealt with: what they wrote about it goes too, and the day it was dealt with is what the year counts from.
    await editor.call("POST", `/admin/reports/${row.id}/hide`, { tell: false });
    assert.equal(await t.prisma.visitComment.count({ where: { id: comment.id } }), 0);
    const after = await t.prisma.contentReport.findUniqueOrThrow({ where: { id: row.id } });
    assert.deepEqual([after.status, after.details, after.commentText], ["actioned", null, `${t.tag} nasty`]);
    const { pruneReports } = await import("../server/src/lib/moderation.ts");
    await pruneReports(new Date(Date.now() + 364 * 86_400_000));
    assert.equal(await t.prisma.contentReport.count({ where: { id: row.id } }), 1);
    await pruneReports(new Date(Date.now() + 366 * 86_400_000));
    assert.equal(await t.prisma.contentReport.count({ where: { id: row.id } }), 0);
  } finally { await t.done(); }
});

test("anything called illegal is first in the editors' list", { skip }, async () => {
  const t = await table();
  try {
    const editor = await t.join("Ed", EDITOR), a = await t.join("Ana"), b = await t.join("Ben"), c = await t.join("Cy");
    await a.call("POST", "/reports", { userId: b.id, reason: "illegal" });
    await a.call("POST", "/reports", { userId: c.id, reason: "spam" });
    const list = (await editor.call("GET", "/admin/reports")).reports as Json[];
    const at = (id: string) => list.findIndex((r) => r.reportedUser?.id === id);
    assert.ok(at(b.id) >= 0 && at(b.id) < at(c.id));
    // A child being harmed goes above it. Said again with something milder, the worse one stays.
    await b.call("POST", "/reports", { userId: c.id, reason: "child" });
    await b.call("POST", "/reports", { userId: c.id, reason: "under16" });
    await a.call("POST", "/reports", { userId: c.id, reason: "shows-me" });
    const now = (await editor.call("GET", "/admin/reports")).reports as Json[];
    const place = (id: string) => now.findIndex((r) => r.reportedUser?.id === id);
    assert.ok(place(c.id) < place(b.id));
    assert.deepEqual([now[place(c.id)].reason, now[place(c.id)].reporters], ["child", 2]);
  } finally { await t.done(); }
});

test("one report hides a post or a comment from everyone but its owner, until an editor says it's fine", { skip }, async () => {
  const t = await table();
  try {
    const editor = await t.join("Ed", EDITOR), a = await t.join("Ana"), b = await t.join("Ben"), c = await t.join("Cy");
    await t.befriend(a, b); await t.befriend(a, c); await t.befriend(b, c);
    await t.visit(a, "Ana Diner"); await t.visit(c, "Cy Corner");
    const post = await t.prisma.visitEntry.findFirstOrThrow({ where: { userId: a.id } }), other = await t.prisma.visitEntry.findFirstOrThrow({ where: { userId: c.id } });
    const said = await t.prisma.visitComment.create({ data: { visitId: other.id, userId: a.id, text: `${t.tag} hm` } });
    const seen = async (who: Json) => [/Ana Diner/.test(names(await who.call("GET", "/feed"))), (await who.raw("GET", `/visits/${post.id}/comments`)).status === 200,
      (await who.raw("GET", `/friends/${a.id}/visits/${post.id}`)).status === 200, /Ana Diner/.test(names(await who.call("GET", `/friends/${a.id}/profile`)))];
    const comments = async (who: Json) => ((await who.call("GET", `/visits/${other.id}/comments`)).comments as Json[]).length;
    assert.deepEqual(await seen(c), [true, true, true, true]);
    assert.equal(await comments(b), 1);

    await b.call("POST", "/reports", { visitId: post.id, reason: "inappropriate" });
    await b.call("POST", "/reports", { commentId: said.id, reason: "harassment" });
    assert.deepEqual(await seen(c), [false, false, false, false]);
    assert.equal(await comments(c), 0);
    // A comment that's reported doesn't take the post under it down.
    assert.match(names(await b.call("GET", "/feed")), /Cy Corner/);
    // Its owner still has it.
    assert.match(names(await a.call("GET", "/me/export")), /Ana Diner/);

    const list = ((await editor.call("GET", "/admin/reports")).reports as Json[]).filter((r) => r.reportedUser?.id === a.id);
    for (const r of list) await editor.call("POST", `/admin/reports/${r.id}/dismiss`);
    assert.deepEqual(await seen(c), [true, true, true, true]);
    assert.equal(await comments(c), 1);
    // Cleared once: reporting it again doesn't take it down, but an editor hears about it.
    await b.call("POST", "/reports", { visitId: post.id, reason: "inappropriate" });
    assert.deepEqual(await seen(c), [true, true, true, true]);
    assert.ok(((await editor.call("GET", "/admin/reports")).reports as Json[]).some((r) => r.visitId === post.id));
  } finally { await t.done(); }
});

test("a reported crew is taken down whole, and everyone who was in it hears why", { skip }, async () => {
  const t = await table();
  try {
    const editor = await t.join("Ed", EDITOR), bad = await t.join("Bram"), pal = await t.join("Pia");
    await t.befriend(bad, pal);
    const crew = await bad.call("POST", "/crews", { name: t.tag, memberIds: [pal.id] });
    for (const p of [bad, pal]) { await p.call("GET", "/chats"); await p.call("POST", `/chats/crews/${crew.id}/join`); }
    await bad.call("POST", `/chats/with/crew:${crew.id}/messages`, { id: `m-${t.tag}`, text: "Something nasty" });
    await pal.call("POST", "/reports", { crewId: crew.id, reason: "harassment" });
    const { reports } = await editor.call("GET", "/admin/reports"), r = reports.find((x: Json) => x.kind === "crew");
    assert.match(JSON.stringify(r), /Bram: Something nasty/);
    await editor.call("POST", `/admin/reports/${r.id}/keep`);
    const kept = (await editor.call("GET", "/admin/kept")).kept.find((k: Json) => k.kind === "crew" && k.words === t.tag);
    assert.match(JSON.stringify((await t.prisma.keptThing.findUniqueOrThrow({ where: { id: kept.id } })).data), /Something nasty/);
    // Everybody in it still sees the crew, so its report stays, to delete it next. The copy outlives that.
    assert.equal((await editor.call("POST", `/admin/reports/${r.id}/hide`, {})).reports, 1);
    await editor.call("POST", `/admin/kept/${kept.id}/release`);
    assert.equal(await t.prisma.crew.count({ where: { id: crew.id } }), 0);
    assert.equal(await t.prisma.chatMessage.count({ where: { id: `m-${t.tag}` } }), 0);
    for (const p of [bad, pal]) assert.match((await p.call("GET", "/me")).user.notices[0].text, new RegExp(`We removed the crew "${t.tag}"`));
    assert.ok(!(await editor.call("GET", "/admin/reports")).reports.some((x: Json) => x.id === r.id));
  } finally { await t.done(); }
});
