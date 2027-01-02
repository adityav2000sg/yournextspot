import assert from "node:assert/strict";
import test from "node:test";

// Put back after an objection, and kept for the police, over the real routes. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
const EDITOR = "editor-kept@example.com";
process.env.ADMIN_EMAILS = [process.env.ADMIN_EMAILS, EDITOR].filter(Boolean).join(",");
type Json = Record<string, any>;

async function table() {
  const { prisma } = await import("../server/src/prisma.ts");
  const routers = await Promise.all([
    import("../server/src/routes/admin.ts").then((m) => m.adminRouter),
    import("../server/src/routes/visitsSocial.ts").then((m) => m.visitsSocialRouter),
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
  const tag = `keptthing-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  await prisma.user.deleteMany({ where: { email: EDITOR } });
  const join = async (name: string, email = `${tag}-${name}@example.com`) => {
    const user = await prisma.user.create({ data: { email, displayName: name, shareVisits: true } });
    const token = signToken({ userId: user.id, email });
    const raw = async (method: string, path: string, body?: unknown): Promise<{ status: number; body: Json }> => {
      const res = await fetch(base + path, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
      const text = await res.text();
      return { status: res.status, body: text ? JSON.parse(text) : {} };
    };
    const call = async (method: string, path: string, body?: unknown) => {
      const r = await raw(method, path, body);
      assert.ok(r.status < 300, `${method} ${path}: ${r.status} ${JSON.stringify(r.body)}`);
      return r.body;
    };
    return { id: user.id, call, raw };
  };
  const editor = await join("Ed", EDITOR), ana = await join("Ana"), ben = await join("Ben");
  await prisma.friendship.create({ data: { requesterId: ana.id, addresseeId: ben.id, status: "accepted" } });
  await ana.call("PUT", `/visits/${tag}-diner`, {
    place: { key: `${tag}-d`, name: "Ana Diner", lat: 1.3, lng: 103.8, city: "Singapore", country: "SG", experience: "restaurant", applePlaceId: `${tag}-d` },
    visitDate: new Date().toISOString(), verdict: 4, vibes: ["cosy"], answers: {}, withNames: ["Zed"], note: "good soup",
  });
  const visit = await prisma.visitEntry.findFirstOrThrow({ where: { userId: ana.id } });
  const seen = async () => /Ana Diner/.test(JSON.stringify(await ben.call("GET", "/feed")));
  const row = async () => ((await editor.call("GET", "/admin/reports")).reports as Json[]).find((r) => r.reportedUser?.id === ana.id);
  const kept = async () => ((await editor.call("GET", "/admin/kept")).kept as Json[]).filter((k) => ["Ana", "Ben"].includes(k.who));
  const done = async () => {
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.keptThing.deleteMany({ where: { ownerId: { in: [ana.id, ben.id] } } });
    await prisma.contentReport.deleteMany({ where: { OR: [{ reportedUserId: { in: [ana.id, ben.id] } }, { details: { startsWith: tag } }] } });
    await prisma.user.deleteMany({ where: { OR: [{ email: { startsWith: tag } }, { email: EDITOR }] } });
  };
  return { prisma, tag, editor, ana, ben, visit, seen, row, kept, done };
}

test.after(async () => { if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect(); });

test("a visit taken down by mistake goes back as it was, and its owner is told", { skip }, async () => {
  const t = await table();
  try {
    const before = await t.prisma.visitEntry.findUniqueOrThrow({ where: { id: t.visit.id } });
    await t.ben.call("POST", "/reports", { visitId: t.visit.id, reason: "inappropriate" });
    await t.editor.call("POST", `/admin/reports/${(await t.row())!.id}/hide`);
    assert.equal(await t.prisma.visitEntry.count({ where: { id: t.visit.id } }), 0);
    const [k] = await t.kept();
    assert.deepEqual([k.police, k.kind, k.words, k.who], [false, "visit", "Ana Diner", "Ana"]);
    // Editors only.
    for (const path of ["GET /admin/kept", `POST /admin/kept/${k.id}/restore`, `POST /admin/kept/${k.id}/release`]) {
      const [m, p] = path.split(" ");
      assert.equal((await t.ana.raw(m, p)).status, 403, path);
    }

    await t.editor.call("POST", `/admin/kept/${k.id}/restore`);
    const { updatedAt: _a, ...was } = before, { updatedAt: _b, ...now } = await t.prisma.visitEntry.findUniqueOrThrow({ where: { id: t.visit.id } });
    assert.deepEqual(now, was);
    assert.equal(await t.seen(), true, "the old report hides it again");
    assert.deepEqual(await t.kept(), []);
    const notices = (await t.ana.call("GET", "/me")).user.notices as Json[];
    assert.match(notices[1].text, /Ana Diner[\s\S]+it's back/);
    assert.equal((await t.editor.raw("POST", `/admin/kept/${k.id}/restore`)).status, 404);
  } finally { await t.done(); }
});

test("a comment goes back too, but not when what it was on has gone", { skip }, async () => {
  const t = await table();
  try {
    const say = async (text: string) => {
      const c = await t.prisma.visitComment.create({ data: { visitId: t.visit.id, userId: t.ben.id, text } });
      await t.ana.call("POST", "/reports", { commentId: c.id, reason: "harassment" });
      const r = ((await t.editor.call("GET", "/admin/reports")).reports as Json[]).find((x) => x.commentText === text)!;
      await t.editor.call("POST", `/admin/reports/${r.id}/hide`, { tell: false });
      return (await t.kept()).find((k) => k.words === text)!;
    };
    const one = await say(`${t.tag} one`), two = await say(`${t.tag} two`);
    await t.editor.call("POST", `/admin/kept/${one.id}/restore`);
    assert.deepEqual(((await t.ana.call("GET", `/visits/${t.visit.id}/comments`)).comments as Json[]).map((c) => c.text), [`${t.tag} one`]);
    await t.ana.call("DELETE", `/visits/${t.tag}-diner`);
    assert.equal((await t.editor.raw("POST", `/admin/kept/${two.id}/restore`)).status, 409);
    // It goes with its owner's account, and by itself after 30 days.
    assert.equal((await t.kept()).length, 1);
    await t.ben.call("DELETE", "/me");
    assert.equal(await t.prisma.keptThing.count({ where: { id: two.id } }), 0);
  } finally { await t.done(); }
});

test("kept for the police: hidden, not told, outlives the account, and gone after a year", { skip }, async () => {
  const t = await table();
  try {
    const { pruneKept } = await import("../server/src/lib/kept.ts");
    const { pruneReports } = await import("../server/src/lib/moderation.ts");
    await t.ben.call("POST", "/reports", { visitId: t.visit.id, reason: "spam" });
    await t.editor.call("POST", `/admin/reports/${(await t.row())!.id}/dismiss`);
    assert.equal(await t.seen(), true);
    // Cleared once, but this time it's kept: hidden all the same.
    await t.ben.call("POST", "/reports", { visitId: t.visit.id, reason: "child", details: `${t.tag} please look` });
    const r = (await t.row())!;
    assert.equal(r.reason, "child");
    await t.editor.call("POST", `/admin/reports/${r.id}/keep`);
    assert.equal(await t.seen(), false);
    assert.equal(await t.row(), undefined);
    // Its owner still has it, and hears nothing.
    assert.match(JSON.stringify(await t.ana.call("GET", "/me/export")), /Ana Diner/);
    assert.deepEqual((await t.ana.call("GET", "/me")).user.notices, []);

    await t.ana.call("DELETE", "/me");
    const [k] = await t.kept();
    assert.deepEqual([k.police, k.gone, k.words], [true, true, "Ana Diner"]);
    const data = (await t.prisma.keptThing.findUniqueOrThrow({ where: { id: k.id } })).data as Json;
    assert.deepEqual([data.row.note, data.owner.email, data.reports.length], ["good soup", `${t.tag}-Ana@example.com`, 2]);
    assert.equal((await t.editor.raw("POST", `/admin/kept/${k.id}/restore`)).status, 404, "not something to put back");

    const day = (n: number) => new Date(Date.now() + n * 86_400_000);
    await pruneKept(day(364));
    assert.equal((await t.kept()).length, 1);
    await pruneReports(day(366));
    assert.equal(await t.prisma.contentReport.count({ where: { id: r.id } }), 1, "the report goes before what's kept");
    await pruneKept(day(366));
    assert.deepEqual(await t.kept(), []);
    assert.equal((await t.prisma.contentReport.findUniqueOrThrow({ where: { id: r.id } })).status, "actioned");
  } finally { await t.done(); }
});

test("when the police are done, the report opens again and it stays hidden until an editor decides", { skip }, async () => {
  const t = await table();
  try {
    await t.ben.call("POST", "/reports", { visitId: t.visit.id, reason: "illegal" });
    const { id } = (await t.row())!;
    await t.editor.call("POST", `/admin/reports/${id}/keep`);
    // Twice is one.
    await t.editor.call("POST", `/admin/reports/${id}/keep`);
    const all = await t.kept();
    assert.equal(all.length, 1);
    await t.editor.call("POST", `/admin/kept/${all[0].id}/release`);
    assert.deepEqual([await t.seen(), (await t.row())?.id], [false, id]);
    // Somebody reported, with nothing of theirs to keep but who they are.
    await t.ben.call("POST", "/reports", { userId: t.ana.id, reason: "child" });
    const who = ((await t.editor.call("GET", "/admin/reports")).reports as Json[]).find((r) => r.kind === "user" && r.reportedUser?.id === t.ana.id)!;
    await t.editor.call("POST", `/admin/reports/${who.id}/keep`);
    assert.equal((await t.kept())[0].kind, "user");
    // A person isn't hidden by it, so they're still in the list, to be banned.
    assert.ok(((await t.editor.call("GET", "/admin/reports")).reports as Json[]).some((r) => r.id === who.id));
  } finally { await t.done(); }
});

test("a message is kept with what was said around it", { skip }, async () => {
  const t = await table();
  const roomId = `${t.tag}-room`;
  try {
    const [a, b] = [t.ana.id, t.ben.id].sort();
    await t.prisma.chatRoom.create({ data: { id: roomId, pairKey: `${a}:${b}`, seats: { create: [{ userId: a }, { userId: b }] } } });
    for (let i = 0; i < 5; i++) await t.prisma.chatMessage.create({ data: { id: `${t.tag}-${i}`, roomId, userId: i % 2 ? t.ana.id : t.ben.id, kind: "text", text: `line ${i}`, createdAt: new Date(Date.now() - (10 - i) * 1000) } });
    await t.ana.call("POST", "/reports", { messageId: `${t.tag}-2`, reason: "child" });
    const r = ((await t.editor.call("GET", "/admin/reports")).reports as Json[]).find((x) => x.commentText === "line 2")!;
    await t.editor.call("POST", `/admin/reports/${r.id}/keep`);
    const [k] = await t.kept();
    const data = (await t.prisma.keptThing.findUniqueOrThrow({ where: { id: k.id } })).data as Json;
    assert.deepEqual(data.chat.map((m: Json) => m.text), ["line 0", "line 1", "line 2", "line 3", "line 4"]);
    assert.equal(data.people.length, 2);
    // The other one can still read it, so its report stays, to delete it next. The copy outlives that.
    assert.equal((await t.editor.call("POST", `/admin/reports/${r.id}/hide`, { tell: false })).reports, 1);
    assert.equal(await t.prisma.chatMessage.count({ where: { id: `${t.tag}-2` } }), 0);
    assert.equal(await t.prisma.keptThing.count({ where: { id: k.id } }), 1);
    await t.editor.call("POST", `/admin/kept/${k.id}/release`);
    await t.editor.call("POST", `/admin/kept/${(await t.kept())[0].id}/restore`);
    assert.equal((await t.prisma.chatMessage.findUniqueOrThrow({ where: { id: `${t.tag}-2` } })).text, "line 2");
  } finally { await t.prisma.chatRoom.deleteMany({ where: { id: roomId } }); await t.done(); }
});
