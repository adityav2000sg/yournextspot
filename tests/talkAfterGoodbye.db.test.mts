import assert from "node:assert/strict";
import crypto from "node:crypto";
import http2 from "node:http2";
import test from "node:test";
import type { AddressInfo } from "node:net";

// Somebody who commented on a visit and can't see it any more hears nothing further of it: no alert, nothing in Activity.
test("unfriended, removed or shut out, the talk on a visit goes on without you", { skip: !process.env.DATABASE_URL }, async () => {
  Object.assign(process.env, { APNS_KEY_ID: "KEY", APNS_KEY: crypto.generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" }) });
  const told: string[] = [];
  const apple = http2.createServer((req, res) => { told.push(String(req.headers[":path"]).split("/").pop()!); req.resume().on("end", () => res.end()); }).listen(0);
  const open: http2.ServerHttp2Session[] = [];
  apple.on("session", (s) => open.push(s));
  const { prisma } = await import("../server/src/prisma.ts");
  const { hosts } = await import("../server/src/lib/push.ts");
  const { befriend } = await import("../server/src/lib/social.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { peopleRouter } = await import("../server/src/routes/people.ts");
  const { visitsSocialRouter } = await import("../server/src/routes/visitsSocial.ts");
  const { followsRouter } = await import("../server/src/routes/follows.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { default: express } = await import("express");
  hosts.sandbox = `http://127.0.0.1:${(apple.address() as AddressInfo).port}`;
  const app = express().use(express.json());
  for (const r of [nativeRouter, followsRouter, peopleRouter, visitsSocialRouter]) app.use(r);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const tag = `talk-${Date.now()}`;
  const as = (u: { id: string; email: string }) => async (method: string, path: string, body?: unknown) => {
    const r = await fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}${path}`, { method, headers: { authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}`, "content-type": "application/json" }, ...(body ? { body: JSON.stringify(body) } : {}) });
    assert.ok(r.ok, `${method} ${path}: ${r.status}`);
    return r.status === 204 ? {} : r.json();
  };
  try {
    const make = (n: string, account: string) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: `${n} ${tag}`, account } });
    const ana = await make("ana", "private"), out = [await make("ex", "public"), await make("removed", "public")], still = await make("still", "public");
    const [ex, removed] = out;
    await befriend(ana.id, ex.id); await befriend(ana.id, still.id);
    await prisma.follow.create({ data: { followerId: removed.id, followeeId: ana.id, status: "accepted" } });
    for (const u of [...out, still]) await prisma.pushToken.create({ data: { token: `${tag}-${u.id}`, userId: u.id, sandbox: true } });
    const visit = async () => prisma.visitEntry.create({ data: { userId: ana.id, clientKey: crypto.randomUUID(), verdict: 5, visitDate: new Date(), customName: `Kiln ${tag}`, customCategory: "bar", city: "London", lat: 51.5, lng: -0.1 } });
    const [first, second] = [await visit(), await visit()];
    for (const u of [...out, still]) for (const v of [first, second]) await as(u)("POST", `/visits/${v.id}/comments`, { text: "Looks good" });
    await as(ana)("DELETE", `/friends/${ex.id}`); await as(ana)("DELETE", `/followers/${removed.id}`);
    await new Promise((r) => setTimeout(r, 300)); told.length = 0;
    // An hour later, as far as "one alert an hour" goes: nobody has been told about this visit yet.
    const third = await visit();
    await prisma.visitComment.createMany({ data: [...out, still].map((u) => ({ visitId: third.id, userId: u.id, text: "Early" })) });
    for (const v of [first, third]) await as(ana)("POST", `/visits/${v.id}/comments`, { text: "Only for friends" });
    await new Promise((r) => setTimeout(r, 500));
    assert.deepEqual([...new Set(told)], [`${tag}-${still.id}`], "alerts");
    for (const u of out) assert.ok(!JSON.stringify(await as(u)("GET", "/activity?follows=1")).includes("Only for friends"), `${u.displayName} reads it in Activity`);
    assert.ok(JSON.stringify(await as(still)("GET", "/activity?follows=1")).includes("Only for friends"), "a friend does");
    // Just me, after the talk began: gone for the friend too.
    await prisma.visitEntry.updateMany({ where: { userId: ana.id }, data: { justMe: true } });
    assert.ok(!JSON.stringify(await as(still)("GET", "/activity?follows=1")).includes("Only for friends"), "Just me");
  } finally {
    await prisma.user.deleteMany({ where: { email: { startsWith: tag } } });
    await prisma.$disconnect();
    server.closeAllConnections(); server.close();
    open.forEach((s) => s.destroy()); apple.close();
  }
});
