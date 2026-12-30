import assert from "node:assert/strict";
import http from "node:http";
import test from "node:test";

// What a sign-in may do once it's cancelled, and what's left once an account is deleted. Skipped without a database.
const skip = !process.env.DATABASE_URL;

test.after(async () => {
  if (!skip) await (await import("../server/src/prisma.ts")).prisma.$disconnect();
});

async function serve(mount: (app: any) => Promise<void>) {
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  await mount(app);
  (await import("../server/src/lib/asyncErrors.ts")).catchAsyncErrors(app);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  return { base: `http://127.0.0.1:${(server.address() as { port: number }).port}`, close: () => { server.closeAllConnections(); server.close(); } };
}

test("a cancelled sign-in can't read, rename or delete the account", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { signToken, readToken, revokeSignIn, revokeAllTokens } = await import("../server/src/lib/auth.ts");
  const s = await serve(async (app) => app.use("/auth", (await import("../server/src/routes/auth.ts")).authRouter));
  const u = await prisma.user.create({ data: { email: `safe-${Date.now()}@example.com`, displayName: "Sam" } });
  const ask = (token: string, method: string, path: string, body?: object) =>
    fetch(s.base + path, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
  const refused = async (token: string) => {
    assert.deepEqual(await (await ask(token, "GET", "/auth/me")).json(), { user: null });
    assert.equal((await ask(token, "PATCH", "/auth/me", { displayName: "Not Sam" })).status, 401);
    assert.equal((await ask(token, "DELETE", "/auth/account")).status, 401);
    assert.equal((await prisma.user.findUniqueOrThrow({ where: { id: u.id } })).displayName, "Sam");
  };
  try {
    const mint = () => signToken({ userId: u.id, email: u.email });
    const one = mint(), other = mint();
    assert.equal((await (await ask(one, "GET", "/auth/me")).json()).user.email, u.email);
    await revokeSignIn(readToken({ headers: { authorization: `Bearer ${one}` } } as never)!);
    await refused(one);
    assert.equal((await ask(other, "POST", "/auth/logout")).status, 204);
    await refused(other);   // signing out on the web cancels it too
    const old = mint();
    await new Promise((r) => setTimeout(r, 1100));
    await revokeAllTokens(u.id);
    await refused(old);
    assert.equal((await ask(mint(), "DELETE", "/auth/account")).status, 204);
    assert.equal(await prisma.user.count({ where: { id: u.id } }), 0);
  } finally {
    await prisma.user.deleteMany({ where: { id: u.id } });
    s.close();
  }
});

test("after Delete account, no table holds the person's id, email or words", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { deleteAccount } = await import("../server/src/lib/account.ts");
  const at = Date.now(), email = `gone-${at}@example.com`, words = `secret-${at}`;
  const gone = await prisma.user.create({ data: { email, displayName: words, friendCode: `G${at}`, username: `g${at}` } });
  const stays = await prisma.user.create({ data: { email: `stays-${at}@example.com`, displayName: "Stays", sourceRef: gone.id } });
  const empty = async () => {
    const columns = await prisma.$queryRaw<{ t: string }[]>`SELECT table_name AS t FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE'`;
    const found: string[] = [];
    for (const { t } of columns) {
      const rows = await prisma.$queryRawUnsafe<{ row: string }[]>(`SELECT x::text AS row FROM "${t}" x WHERE strpos(x::text, $1) > 0 OR strpos(x::text, $2) > 0 OR strpos(x::text, $3) > 0`, gone.id, email, words);
      for (const r of rows) found.push(`${t}: ${r.row.slice(0, 200)}`);
    }
    return found;
  };

  // A row in every table that holds something of a person's. Add new tables here.
  const visit = await prisma.visitEntry.create({ data: { userId: gone.id, customName: words, customCategory: "bar", visitDate: new Date(), note: words, companion: words, clientKey: words } });
  const theirVisit = await prisma.visitEntry.create({ data: { userId: stays.id, customName: "Kiln", customCategory: "bar", visitDate: new Date() } });
  const room = await prisma.chatRoom.create({ data: { pairKey: [gone.id, stays.id].sort().join(":"), seats: { create: [{ userId: gone.id }, { userId: stays.id }] } } });
  const card = await prisma.chatPlace.create({ data: { roomId: room.id, placeKey: words, place: { name: words }, wants: { create: { userId: gone.id } } } });
  await prisma.chatMessage.create({ data: { id: `m-${at}`, roomId: room.id, userId: gone.id, kind: "text", text: words, cardId: card.id, reactions: { create: { userId: gone.id, kind: "like" } } } });
  const outing = await prisma.outing.create({ data: { creatorId: gone.id, editedById: gone.id, place: { name: "Kiln" }, visitDate: new Date(), members: { create: [{ userId: stays.id, status: "joined", invitedById: gone.id }, { userId: gone.id, status: "joined" }] } } });
  await prisma.tabMark.create({ data: { outingId: outing.id, debtor: "n:sam", payer: `u:${stays.id}`, cents: 100, batch: "b", byId: gone.id } });
  const alone = await prisma.outing.create({ data: { creatorId: gone.id, place: { name: words }, visitDate: new Date(), members: { create: { userId: gone.id, status: "joined" } } } });
  await prisma.outingGuest.createMany({ data: [{ token: `a-${at}`, outingId: outing.id, name: "Mo", invitedById: gone.id }, { token: `b-${at}`, outingId: outing.id, name: "Jo", invitedById: stays.id, claimedById: gone.id }] });
  const shared = await prisma.crew.create({ data: { name: "Ours", members: { create: [{ userId: gone.id }, { userId: stays.id }] }, places: { create: { placeKey: "k", place: {}, addedById: gone.id } } } });
  const crewRoom = await prisma.chatRoom.create({ data: { crewId: shared.id, seats: { create: [{ userId: gone.id }, { userId: stays.id }] } } });
  await prisma.crewOut.create({ data: { crewId: shared.id, userId: gone.id } });
  await prisma.chatVote.create({ data: { id: `v-${at}`, roomId: crewRoom.id, userId: gone.id, options: [{ placeKey: "k", place: { name: words } }], ballots: { create: { userId: gone.id, placeKey: "k" } }, messages: { create: { id: `cv-${at}`, roomId: crewRoom.id, userId: gone.id, kind: "vote" } } } });
  await prisma.chatTrip.create({ data: { id: `t-${at}`, roomId: crewRoom.id, userId: gone.id, tripId: words, trip: { title: words }, messages: { create: { id: `ct-${at}`, roomId: crewRoom.id, userId: gone.id, kind: "trip" } } } });
  const theirs = await prisma.chatTrip.create({ data: { id: `u-${at}`, roomId: crewRoom.id, userId: stays.id, tripId: "theirs", trip: { title: "Lisbon" }, stops: { create: { placeKey: "k", place: { name: words }, userId: gone.id } } } });
  const both = await prisma.chatPlace.create({ data: { roomId: crewRoom.id, placeKey: words, place: { name: words }, wants: { create: { userId: gone.id } } } });
  await prisma.chatMessage.createMany({ data: [{ id: `cp-${at}`, roomId: crewRoom.id, userId: gone.id, kind: "place", cardId: both.id }, { id: `cs-${at}`, roomId: crewRoom.id, userId: stays.id, kind: "text", text: "Still here" }] });
  const own = await prisma.crew.create({ data: { name: words, members: { create: { userId: gone.id } } } });
  await prisma.crewLink.create({ data: { token: `c-${at}`, crewId: shared.id, invitedById: gone.id } });
  await prisma.friendship.create({ data: { requesterId: gone.id, addresseeId: stays.id, status: "accepted" } });
  await prisma.follow.create({ data: { followerId: gone.id, followeeId: stays.id } });
  await prisma.friendMute.createMany({ data: [{ userId: gone.id, mutedId: stays.id }, { userId: stays.id, mutedId: gone.id }] });
  await prisma.activityNote.createMany({ data: [{ userId: gone.id, kind: "joined", byId: stays.id }, { userId: stays.id, kind: "joined", byId: gone.id }] });
  await prisma.visitComment.create({ data: { visitId: theirVisit.id, userId: gone.id, text: words } });
  await prisma.visitChili.create({ data: { visitId: theirVisit.id, userId: gone.id } });
  await prisma.placeList.create({ data: { userId: gone.id, clientKey: words, name: words, shareToken: words } });
  await prisma.cloudPhoto.create({ data: { userId: gone.id, visitClientKey: words, objectKey: `u/${gone.id}/x.jpg`, contentType: "image/jpeg", bytes: 1 } });
  await prisma.avatar.create({ data: { userId: gone.id, data: Buffer.from("x") } });
  await prisma.pushToken.create({ data: { token: `t-${at}`, userId: gone.id } });
  await prisma.keptValue.create({ data: { userId: gone.id, key: "k", value: words } });
  await prisma.tripPlan.create({ data: { userId: gone.id, id: words, trip: { name: words }, changedAt: new Date() } });
  await prisma.cityGuide.create({ data: { userId: gone.id, token: words, slug: words, city: "Lisbon", places: [] } });
  await prisma.hotTakesShare.create({ data: { token: words, userId: gone.id, year: 2026, data: { name: words } } });
  await prisma.tabLink.create({ data: { token: words, ownerId: gone.id, person: "n:mo", name: "Mo" } });
  await prisma.linkPlace.create({ data: { link: words, userId: gone.id, placeKey: "k", name: "K", lat: 1, lng: 1 } });
  await prisma.instagramLink.create({ data: { igId: words, userId: gone.id } });
  await prisma.sentReel.create({ data: { id: words, userId: gone.id, names: [words] } });
  await prisma.contactWatch.create({ data: { ownerId: gone.id, hash: words } });
  await prisma.usernameRequest.create({ data: { userId: gone.id, oldUsername: "a", username: "b", reason: words } });
  await prisma.notice.create({ data: { userId: gone.id, title: "t", text: words } });
  await prisma.inviteOfferCode.create({ data: { code: `o-${at}`, expiresAt: new Date(), userId: gone.id } });
  await prisma.appDiagnostic.create({ data: { userId: gone.id, kind: "crash", appVersion: "1", build: "1", os: "1", device: "1", signature: "s", payload: {} } });
  await prisma.otpCode.create({ data: { email, codeHash: "x", expiresAt: new Date() } });
  await prisma.aiUsage.create({ data: { day: "2026-12-30", kind: `phone:${gone.id}`, count: 1 } });
  await prisma.rateHit.create({ data: { name: "x", key: gone.id, at: new Date() } });
  // Their report on someone else, dealt with, and someone else's on them.
  await prisma.contentReport.createMany({ data: [
    { reporterId: gone.id, visitId: theirVisit.id, reason: "other", details: words, status: "dismissed" },
    { reporterId: stays.id, reportedUserId: gone.id, visitId: visit.id, reason: "other" }] });
  assert.ok((await empty()).length > 40, "the rows are there to begin with");
  try {
    await deleteAccount(gone.id);
    assert.deepEqual(await empty(), []);
    // What belongs to the other person is still theirs.
    assert.equal(await prisma.chatMessage.count({ where: { roomId: crewRoom.id } }), 1);
    assert.ok(await prisma.chatTrip.findUnique({ where: { id: theirs.id } }));
    assert.ok(await prisma.visitEntry.findUnique({ where: { id: theirVisit.id } }));
    assert.ok(await prisma.outing.findUnique({ where: { id: outing.id } }));
    assert.ok(await prisma.crew.findUnique({ where: { id: shared.id }, include: { places: true } }).then((c) => c?.places.length));
    assert.equal(await prisma.outing.count({ where: { id: alone.id } }) + await prisma.crew.count({ where: { id: own.id } }), 0);
    assert.equal(await prisma.contentReport.count({ where: { reporterId: stays.id } }), 1);
  } finally {
    await prisma.contentReport.deleteMany({ where: { OR: [{ reporterId: stays.id }, { visitId: theirVisit.id }] } });
    await prisma.appDiagnostic.deleteMany({ where: { signature: "s" } });
    await prisma.inviteOfferCode.deleteMany({ where: { code: `o-${at}` } });
    await prisma.crew.deleteMany({ where: { id: shared.id } });
    await prisma.user.deleteMany({ where: { id: { in: [stays.id, gone.id] } } });
    await prisma.outing.deleteMany({ where: { id: outing.id } });
  }
});

test("a new column holding somebody's id is either cleared with their account or known here", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const loose = await prisma.$queryRaw<{ c: string }[]>`
    SELECT c.table_name || '.' || c.column_name AS c FROM information_schema.columns c
    WHERE c.table_schema = 'public' AND c.column_name ~* '(user|owner|by|friend|viewer|follower|followee|blocker|blocked|reporter|creator|member|muted|requester|addressee|sender|author)id$'
      AND NOT EXISTS (SELECT 1 FROM information_schema.key_column_usage k JOIN information_schema.table_constraints t ON t.constraint_name = k.constraint_name AND t.constraint_type = 'FOREIGN KEY'
        WHERE k.table_name = c.table_name AND k.column_name = c.column_name) ORDER BY 1`;
  // KeptThing: what was taken down goes; what is kept for the police stays on purpose, for a year (lib/kept.ts).
  // Each of the others is cleared by hand in deleteAccount (lib/account.ts). Add a new one there, to the test above, and here.
  assert.deepEqual(loose.map((l) => l.c).sort(), ["ActivityNote.byId", "ActivityNote.userId", "AppDiagnostic.userId", "CrewPlace.addedById", "FriendMute.mutedId", "FriendMute.userId", "KeptThing.ownerId", "Outing.creatorId", "Outing.editedById", "OutingGuest.claimedById", "OutingGuest.invitedById", "OutingMember.invitedById", "TabMark.byId"]);
});

test("every open route that reads who's asking checks the sign-in still counts", async () => {
  const { readdirSync, readFileSync } = await import("node:fs");
  const dir = new URL("../server/src/routes/", import.meta.url);
  for (const f of readdirSync(dir)) assert.ok(!/\breadToken\(/.test(readFileSync(new URL(f, dir), "utf8")), `${f} uses readToken: use requireAuth or liveAuth`);
});

test("a shared link is only opened on the public internet", async () => {
  const { isPublicAddress, openPage } = await import("../server/src/lib/outside.ts");
  for (const ip of ["127.0.0.1", "10.1.2.3", "172.31.0.1", "192.168.1.1", "169.254.169.254", "100.64.0.1", "0.0.0.0", "255.255.255.255", "::1", "::", "fd12::1", "fe80::1", "::ffff:127.0.0.1", "::ffff:7f00:1", "64:ff9b::7f00:1", "2002:7f00:1::", "nonsense"])
    assert.equal(isPublicAddress(ip), false, ip);
  for (const ip of ["8.8.8.8", "104.16.1.1", "2606:4700::1111"]) assert.equal(isPublicAddress(ip), true, ip);
  let asked = 0;
  const inside = http.createServer((_q, r) => { asked++; r.end("inside"); }).listen(0, "127.0.0.1");
  await new Promise((r) => inside.once("listening", r));
  const port = (inside.address() as { port: number }).port;
  for (const found of [[{ address: "127.0.0.1", family: 4 }], [{ address: "8.8.8.8", family: 4 }, { address: "127.0.0.1", family: 4 }], []])
    await assert.rejects(openPage(`http://looks-fine.example:${port}/`, async () => found));
  await assert.rejects(openPage(`http://127.0.0.1:${port}/`));
  await assert.rejects(openPage(`http://[::1]:${port}/`));
  assert.equal(asked, 0);
  inside.close();
});

test("a request made of too many pieces, or too many requests, is refused", async () => {
  const { isTooMany, tooFast } = await import("../server/src/lib/pace.ts");
  assert.equal(isTooMany({ order: Array(20_000).fill("a") }), false);
  assert.equal(isTooMany({ order: Array(20_001).fill("a") }), true);
  assert.equal(isTooMany(Array(15).fill(Array(15_000).fill(1))), true);
  assert.equal(isTooMany(undefined), false);
  const { signToken } = await import("../server/src/lib/auth.ts");
  const go = (userId: string) => {
    let status = 200;
    const res = { set: () => res, status: (n: number) => { status = n; return res; }, json: () => res };
    tooFast({ headers: { authorization: `Bearer ${signToken({ userId, email: "a@example.com" })}` }, ip: "1.1.1.1" } as never, res as never, () => {});
    return status;
  };
  for (let i = 0; i < 1500; i++) assert.equal(go("fast"), 200);
  assert.equal(go("fast"), 429);
  assert.equal(go("someone else"), 200);
});
