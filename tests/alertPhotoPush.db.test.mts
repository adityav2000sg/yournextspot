import assert from "node:assert/strict";
import crypto from "node:crypto";
import http2 from "node:http2";
import test from "node:test";
import type { AddressInfo } from "node:net";

// What Apple is actually sent, with a stand-in for Apple and made-up storage keys. Skipped without a database; CI has one.
test("the alert Apple gets, with and without the photo", { skip: !process.env.DATABASE_URL }, async () => {
  Object.assign(process.env, {
    APNS_KEY_ID: "KEY", APNS_KEY: crypto.generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" }),
    R2_ACCOUNT_ID: "acct", R2_ACCESS_KEY_ID: "id", R2_SECRET_ACCESS_KEY: "secret",
  });
  const got: Record<string, unknown>[] = [];
  const apple = http2.createServer((req, res) => {
    let body = "";
    req.on("data", (c) => { body += c; }).on("end", () => { got.push(JSON.parse(body)); res.statusCode = 400; res.end('{"reason":"Test"}'); });
  }).listen(0);
  const open: http2.ServerHttp2Session[] = [];
  apple.on("session", (s) => open.push(s));
  const said: string[] = [], warn = console.warn;
  console.warn = (...a) => { said.push(a.map(String).join(" ")); };
  const { prisma } = await import("../server/src/prisma.ts");
  const { hosts, pushToUser } = await import("../server/src/lib/push.ts");
  const { befriend } = await import("../server/src/lib/social.ts");
  hosts.sandbox = `http://127.0.0.1:${(apple.address() as AddressInfo).port}`;
  const tag = `apns-${Date.now()}`;
  try {
    const [sara, ben] = await Promise.all(["sara", "ben"].map((n) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: tag, sharePhotos: n === "sara" } })));
    await befriend(sara.id, ben.id);
    await prisma.pushToken.create({ data: { token: tag, userId: ben.id, sandbox: true } });
    const visit = await prisma.visitEntry.create({ data: { userId: sara.id, clientKey: tag, customName: "Kiln", customCategory: "restaurant", verdict: 5, visitDate: new Date() } });
    await prisma.cloudPhoto.create({ data: { userId: sara.id, visitClientKey: tag, objectKey: `u/${sara.id}/x.jpg`, contentType: "image/jpeg", bytes: 9, uploaded: true } });
    const send = async () => {
      await pushToUser(ben.id, { title: "Sara loved Kiln", body: "Words" }, { thread: "because", kind: "because", collapseId: "c", data: { visitId: visit.id }, from: sara.id, photoOf: visit.id });
      return got.pop() as { photo?: string; visitId: string; aps: Record<string, unknown> };
    };
    const a = await send();
    assert.deepEqual([a.aps["mutable-content"], a.aps.alert, a.visitId], [1, { title: "Sara loved Kiln", body: "Words" }, visit.id]);
    const link = new URL(a.photo!);
    assert.deepEqual([link.protocol, link.pathname, link.searchParams.get("X-Amz-Expires")], ["https:", `/u/${sara.id}/x.jpg`, "3600"]);
    await prisma.user.update({ where: { id: sara.id }, data: { sharePhotos: false } });
    const b = await send();
    assert.deepEqual([b.photo, b.aps["mutable-content"], b.aps.alert], [undefined, undefined, a.aps.alert], "hidden: the same words, no photo");
    assert.equal(said.length, 2, "both were refused, so both were logged");
    assert.ok(!said.join().includes("X-Amz") && !said.join().includes("r2."), "no link in the log");
  } finally {
    console.warn = warn;
    await prisma.user.deleteMany({ where: { displayName: tag } });
    await prisma.$disconnect();
    open.forEach((s) => s.destroy());
    apple.close();
  }
});
