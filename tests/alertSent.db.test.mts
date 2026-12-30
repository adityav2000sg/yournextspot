import assert from "node:assert/strict";
import crypto from "node:crypto";
import http2 from "node:http2";
import test from "node:test";
import type { AddressInfo } from "node:net";

// What Apple is actually sent, with a stand-in for Apple. Skipped without a database; CI has one.
test("the alert Apple gets: the words, and where a tap goes", { skip: !process.env.DATABASE_URL }, async () => {
  Object.assign(process.env, {
    APNS_KEY_ID: "KEY", APNS_KEY: crypto.generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" }),
  });
  const got: Record<string, unknown>[] = [];
  const apple = http2.createServer((req, res) => {
    let body = "";
    req.on("data", (c) => { body += c; }).on("end", () => { got.push(JSON.parse(body)); res.end(); });
  }).listen(0);
  const open: http2.ServerHttp2Session[] = [];
  apple.on("session", (s) => open.push(s));
  const { prisma } = await import("../server/src/prisma.ts");
  const { hosts, pushToUser } = await import("../server/src/lib/push.ts");
  const { befriend } = await import("../server/src/lib/social.ts");
  hosts.sandbox = `http://127.0.0.1:${(apple.address() as AddressInfo).port}`;
  const tag = `apns-${Date.now()}`;
  try {
    const [sara, ben] = await Promise.all(["sara", "ben"].map((n) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: tag } })));
    await befriend(sara.id, ben.id);
    await prisma.pushToken.create({ data: { token: tag, userId: ben.id, sandbox: true } });
    const { pushText } = await import("../server/src/lib/pushText.ts");
    const visit = { who: "Sara", place: "Kiln", verdict: 5, kind: "restaurant", area: "Soho", note: null, yesterday: false };
    const went = await pushToUser(ben.id, (l) => pushText.wentTo(visit, l), { thread: "friends", kind: "visit", collapseId: "c", data: { visitId: "v1", userId: sara.id }, from: sara.id });
    assert.equal(went, true, "Apple took it");
    const { aps, ...rest } = got.pop() as { aps: Record<string, unknown> };
    assert.deepEqual(aps.alert, { title: "Sara went to Kiln", body: "It's on your hit list, and the verdict was Obsessed." });
    assert.deepEqual([aps["thread-id"], aps["mutable-content"]], ["friends", undefined]);
    assert.deepEqual(rest, { kind: "visit", visitId: "v1", userId: sara.id });
  } finally {
    await prisma.user.deleteMany({ where: { displayName: tag } });
    await prisma.$disconnect();
    open.forEach((s) => s.destroy());
    apple.close();
  }
});
