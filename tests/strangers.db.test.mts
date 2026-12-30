import assert from "node:assert/strict";
import { readdirSync } from "node:fs";
import test from "node:test";

// A stranger tries every address the server has, with the ids of two friends' things, and must learn nothing and change
// nothing. The routes are found in the routers themselves, so a new one is tried too. Skipped without a database.
const skip = !process.env.DATABASE_URL;
type Layer = { route?: { path: string | string[]; methods: Record<string, boolean> } };

test("a stranger can't read or change what two friends have", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { catchAsyncErrors } = await import("../server/src/lib/asyncErrors.ts");
  const { default: express } = await import("express");
  const at = Date.now(), word = `private${at}`, now = new Date();
  const app = express();
  app.use(express.json());
  const dir = new URL("../server/src/routes/", import.meta.url);
  const found: { method: string; path: string }[] = [];
  const native = (await import(new URL("native.ts", dir).href)).nativeRouter;
  for (const f of ["native.ts", ...readdirSync(dir).filter((f) => f.endsWith(".ts") && f !== "native.ts")]) {
    const under = `/${f.replace(".ts", "")}`;   // each file under its own name, so none hides another's address
    for (const r of new Set(Object.values(await import(new URL(f, dir).href)) as { stack?: Layer[] }[])) {
      if (typeof r !== "function" || !Array.isArray(r.stack) || (r === native && f !== "native.ts")) continue;
      app.use(under, r as never);
      for (const { route } of r.stack) for (const p of route ? [route.path].flat() : []) for (const m of Object.keys(route!.methods)) found.push({ method: m.toUpperCase(), path: under + p });
    }
  }
  assert.ok(found.length > 200, `only ${found.length} routes found`);
  catchAsyncErrors(app);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;

  const make = (n: string) => prisma.user.create({ data: { email: n === "eve" ? `eve-${at}@example.com` : `${n}-${word}@example.com`, displayName: n === "eve" ? "Eve" : `${n} ${word}`, username: `${n}${at}`, friendCode: `${n}${at}`.toUpperCase(), account: n === "eve" ? "public" : "private", chatsAt: now, sharePhotos: true } });
  const [ana, ben, eve] = await Promise.all(["ana", "ben", "eve"].map(make));
  await prisma.friendship.create({ data: { requesterId: ana.id, addresseeId: ben.id, status: "accepted" } });
  const outing = await prisma.outing.create({ data: { creatorId: ana.id, place: { name: word }, visitDate: now, guests: [word], paidBy: `u:${ana.id}`,
    bill: { currency: "S$", total: 40, mode: "equal", people: [{ userId: ana.id }, { userId: ben.id }] }, members: { create: [{ userId: ana.id, status: "joined", visitClientKey: `key-${at}` }, { userId: ben.id, status: "invited" }] } } });
  const visit = await prisma.visitEntry.create({ data: { userId: ana.id, outingId: outing.id, customName: word, customCategory: "bar", city: word, visitDate: now, note: word, companion: word, verdict: 5, clientKey: `key-${at}`, lat: 1.3, lng: 103.8 } });
  const comment = await prisma.visitComment.create({ data: { visitId: visit.id, userId: ben.id, text: word } });
  const list = await prisma.placeList.create({ data: { userId: ana.id, clientKey: `list-${at}`, name: word, items: { create: { placeKey: "k", place: { name: word } } } } });
  const crew = await prisma.crew.create({ data: { name: word, members: { create: [{ userId: ana.id }, { userId: ben.id }] }, places: { create: { placeKey: "k", place: { name: word } } } } });
  const room = await prisma.chatRoom.create({ data: { pairKey: [ana.id, ben.id].sort().join(":"), seats: { create: [{ userId: ana.id }, { userId: ben.id }] } } });
  const card = await prisma.chatPlace.create({ data: { roomId: room.id, placeKey: "k", place: { name: word } } });
  const message = await prisma.chatMessage.create({ data: { id: `m-${at}`, roomId: room.id, userId: ana.id, kind: "text", text: word, cardId: card.id } });
  // The crew's own chat, with a vote and a trip in it, and somebody who was taken out of the crew.
  const crewRoom = await prisma.chatRoom.create({ data: { crewId: crew.id, seats: { create: [{ userId: ana.id }, { userId: ben.id }] } } });
  const vote = await prisma.chatVote.create({ data: { id: `v-${at}`, roomId: crewRoom.id, userId: ana.id, options: [{ placeKey: "k", place: { name: word } }], ballots: { create: { userId: ben.id, placeKey: "k" } } } });
  const chatTrip = await prisma.chatTrip.create({ data: { id: `t-${at}`, roomId: crewRoom.id, userId: ana.id, tripId: `trip-${at}`, trip: { title: word, days: [] }, stops: { create: { placeKey: "k", place: { name: word }, userId: ben.id } } } });
  const said = await prisma.chatMessage.create({ data: { id: `c-${at}`, roomId: crewRoom.id, userId: ana.id, kind: "text", text: word } });
  await prisma.chatMessage.createMany({ data: [{ id: `cv-${at}`, roomId: crewRoom.id, userId: ana.id, kind: "vote", voteId: vote.id }, { id: `ct-${at}`, roomId: crewRoom.id, userId: ana.id, kind: "trip", tripId: chatTrip.id }] });
  await prisma.crewOut.create({ data: { crewId: crew.id, userId: eve.id } });
  const photo = await prisma.cloudPhoto.create({ data: { userId: ana.id, visitClientKey: `key-${at}`, objectKey: `u/${ana.id}/${word}.jpg`, contentType: "image/jpeg", bytes: 10, uploaded: true } });
  await prisma.tripPlan.create({ data: { userId: ana.id, id: `trip-${at}`, trip: { name: word }, changedAt: now } });
  await prisma.keptValue.create({ data: { userId: ana.id, key: "yearGoal", value: word } });
  await prisma.tabLink.create({ data: { token: `tab-${at}`, ownerId: ana.id, person: "n:mo", name: word } });
  await prisma.avatar.create({ data: { userId: ana.id, data: Buffer.from("face") } });
  const guide = await prisma.cityGuide.create({ data: { userId: ana.id, token: `guide-${at}`, slug: `s-${at}`, city: word, live: false, intro: word, places: [{ name: word }] } });
  const ids = [ana.id, ben.id, `crew:${crew.id}`, vote.id, chatTrip.id, said.id, "k", visit.id, `key-${at}`, comment.id, list.id, `list-${at}`, crew.id, room.id, card.id, message.id, photo.id, outing.id, guide.id, `s-${at}`, `trip-${at}`, "yearGoal", `u:${ana.id}`];

  // Everything of theirs, word for word, to compare at the end.
  const theirs = async () => {
    const tables = await prisma.$queryRaw<{ t: string }[]>`SELECT table_name AS t FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY 1`;
    const out: string[] = [];
    for (const { t } of tables) for (const r of await prisma.$queryRawUnsafe<{ row: string }[]>(`SELECT x::text AS row FROM "${t}" x WHERE strpos(x::text, $1) > 0 ORDER BY 1`, word)) out.push(`${t} ${r.row}`);
    return out;
  };
  // Every way of pointing at them a body might take. Routes that want something else say 400, which is fine here.
  const body = JSON.stringify({ id: message.id, ids, userId: ana.id, userIds: [ana.id], friendIds: [ana.id], friendId: ana.id, visitId: visit.id, visitIds: [visit.id], clientKey: `key-${at}`, outingId: outing.id, person: `u:${ana.id}`, with: `u:${ana.id}`,
    crewId: crew.id, placeKey: "k", place: { name: "x" }, tripId: `trip-${at}`, trip: null, removeIds: [ana.id], roomId: room.id, cardId: card.id, replyTo: message.id, text: "hello", kind: "like", want: true, paid: true, settle: true, on: true, name: "x", places: ["k"], members: [ana.id, ben.id], keys: [`key-${at}`], order: [`key-${at}`] });
  const before = await theirs();
  const signed = { authorization: `Bearer ${signToken({ userId: eve.id, email: eve.email })}` };
  // Names of someone who chose public or private show to anyone, so their display names don't count: they're taken out first.
  const names = [ana.displayName!, ben.displayName!], leaks = new Set<string>();
  let asked = 0;
  // Asking to follow, blocking and reporting a person are things a stranger may do; they leave rows of the stranger's own.
  const mayDo = /\/(reports?|blocks?|follow|requests?|friends|showdown|people|mine)\b|\/auth\//;
  try {
    for (const { method, path } of found) {
      if (/\/auth\//.test(path) || /^\/(showdown|auth)\//.test(path)) continue;
      if (method !== "GET" && mayDo.test(path)) continue;
      const params = path.match(/:\w+/g) ?? [];
      const tries = params.length === 0 ? [path] : params.length === 1 ? ids.map((i) => path.replace(/:\w+/, encodeURIComponent(i)))
        : ids.flatMap((a) => ids.map((b) => path.replace(/:\w+/, encodeURIComponent(a)).replace(/:\w+/g, encodeURIComponent(b))));
      await Promise.all(tries.flatMap((url) => [signed, {}].map(async (headers) => {
        const r = await fetch(`${base}${url}${method === "GET" ? `?city=${word}&q=x&lat=1.3&lng=103.8&person=u:${ana.id}&with=${ana.id}` : ""}`, { method, headers: { ...headers, "content-type": "application/json", "x-store-country": "SGP", "x-time-zone": "Asia/Singapore" }, redirect: "manual", signal: AbortSignal.timeout(20_000), ...(method === "GET" ? {} : { body }) });
        asked++;
        let text = await r.text();
        for (const n of names) text = text.replaceAll(n, "");
        text = text.replaceAll(`city=${word}`, "").replaceAll(`"city":"${word}"`, "");   // the city Eve typed herself, said back
        if (text.includes(word)) leaks.add(`${method} ${path} (${"authorization" in headers ? "signed in" : "signed out"}): ${text.slice(Math.max(0, text.indexOf(word) - 80), text.indexOf(word) + 40)}`);
        if (r.status >= 500 && r.status !== 503) leaks.add(`${method} ${path} broke: ${r.status}`);
      })));
    }
    assert.deepEqual([...leaks], []);
    assert.deepEqual(await theirs(), before, "something of theirs changed");
    console.log(`${asked} requests, ${found.length} routes`);
  } finally {
    server.closeAllConnections();
    server.close();
    await prisma.chatRoom.deleteMany({ where: { id: room.id } });
    await prisma.crew.deleteMany({ where: { id: crew.id } });
    await prisma.user.deleteMany({ where: { id: { in: [ana.id, ben.id, eve.id] } } });
    await prisma.outing.deleteMany({ where: { id: outing.id } });
    await prisma.$disconnect();
  }
});
