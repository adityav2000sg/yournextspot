import assert from "node:assert/strict";
import test from "node:test";
import { MAX_PAYLOAD, withPhoto } from "../server/src/lib/push.ts";

const words = { aps: { alert: { title: "Sara loved Kiln, thanks to you", body: "They saw it on yours first." }, "thread-id": "because", sound: "default" }, kind: "because" };

test("a picture goes along, and an alert that would be too big goes as words", () => {
  assert.equal(withPhoto(words, null), words);
  const out = withPhoto(words, "https://photos.example/a.jpg") as typeof words & { photo?: string };
  assert.deepEqual([out.photo, out.aps, out.kind], ["https://photos.example/a.jpg", { ...words.aps, "mutable-content": 1 }, "because"]);
  assert.equal(withPhoto(words, `https://photos.example/${"a".repeat(MAX_PAYLOAD)}`), words);
});

test("a signed link fits in an alert with room to spare", async () => {
  const { S3Client, GetObjectCommand } = await import("../node_modules/@aws-sdk/client-s3/dist-cjs/index.js").then((m) => m.default ?? m);
  const { getSignedUrl } = await import("../node_modules/@aws-sdk/s3-request-presigner/dist-cjs/index.js").then((m) => m.default ?? m);
  const s3 = new S3Client({ region: "auto", endpoint: `https://${"a".repeat(32)}.r2.cloudflarestorage.com`, credentials: { accessKeyId: "a".repeat(32), secretAccessKey: "b".repeat(64) } });
  const url = await getSignedUrl(s3, new GetObjectCommand({ Bucket: "chili-photos", Key: `u/${"c".repeat(25)}/${"d".repeat(36)}.jpg` }), { expiresIn: 3600 });
  const long = { ...words, aps: { ...words.aps, alert: { title: "ł".repeat(120), body: "ł".repeat(280) } } };
  assert.ok("photo" in withPhoto(long, url), `${url.length} characters`);
});

// Who may see it, against a real Postgres. Skipped without a database; CI has one.
test("only a photo this person may see", { skip: !process.env.DATABASE_URL }, async (t) => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { alertPhotoKey, alertPhoto } = await import("../server/src/lib/alertPhoto.ts");
  const { befriend } = await import("../server/src/lib/social.ts");
  const tag = `alert-${Date.now()}`;
  const user = (n: string, over = {}) => prisma.user.create({ data: { email: `${tag}-${n}@example.com`, displayName: tag, ...over } });
  try {
    const sara = await user("sara", { sharePhotos: true }), ben = await user("ben"), eve = await user("eve");
    await befriend(sara.id, ben.id);
    const visit = await prisma.visitEntry.create({ data: { userId: sara.id, clientKey: `${tag}-v`, customName: "Kiln", customCategory: "restaurant", verdict: 5, visitDate: new Date() } });
    const photo = (n: string, over = {}) => prisma.cloudPhoto.create({ data: { userId: sara.id, visitClientKey: `${tag}-v`, objectKey: `${tag}/${n}`, contentType: "image/jpeg", bytes: 500_000, uploaded: true, ...over } });
    const seen = (who = ben.id) => alertPhotoKey(who, visit.id);
    /** Seen before, not while it's so, and seen again after. */
    const hidden = (name: string, on: () => Promise<unknown>, off: () => Promise<unknown>) => t.test(name, async () => {
      assert.equal(await seen(), `${tag}/second`, "before");
      await on(); assert.equal(await seen(), null, "while");
      await off(); assert.equal(await seen(), `${tag}/second`, "after");
    });
    const her = (data: object) => () => prisma.user.update({ where: { id: sara.id }, data });
    const it = (data: object) => () => prisma.visitEntry.update({ where: { id: visit.id }, data });

    assert.equal(await seen(), null, "no photo on it");
    await photo("clip", { contentType: "video/mp4", position: 0 });
    await photo("unfinished", { uploaded: false, position: 0 });
    await photo("huge", { bytes: 7_000_000, position: 0 });
    await photo("third", { position: 2 }); await photo("second", { position: 1 });
    assert.equal(await seen(), `${tag}/second`, "the first real photo");
    assert.equal(await alertPhotoKey(ben.id, "nothing-here"), null);
    assert.equal(await alertPhoto(ben.id, visit.id), null, "no storage here, so no link and no error");

    await hidden("photos not shared", her({ sharePhotos: false }), her({ sharePhotos: true }));
    await hidden("visits not shared", her({ shareVisits: false }), her({ shareVisits: true }));
    await hidden("banned", her({ bannedAt: new Date() }), her({ bannedAt: null }));
    await hidden("Just me", it({ justMe: true }), it({ justMe: false }));
    await hidden("not rated yet", it({ verdict: null }), it({ verdict: 5 }));
    for (const [a, b] of [[sara.id, ben.id], [ben.id, sara.id]]) {
      await hidden("blocked, either way", () => prisma.blockedUser.create({ data: { blockerId: a, blockedId: b } }), () => prisma.blockedUser.deleteMany({ where: { blockerId: a } }));
    }
    await hidden("muted", () => prisma.friendMute.create({ data: { userId: ben.id, mutedId: sara.id } }), () => prisma.friendMute.deleteMany({ where: { userId: ben.id } }));
    await hidden("reported", () => prisma.contentReport.create({ data: { reporterId: eve.id, visitId: visit.id, reason: "other" } }), () => prisma.contentReport.deleteMany({ where: { visitId: visit.id } }));

    await t.test("a shared visit, until they've rated it", async () => {
      const o = await prisma.outing.create({ data: { creatorId: sara.id, place: {}, visitDate: new Date(), members: { create: [{ userId: sara.id, status: "joined" }, { userId: ben.id, status: "invited", invitedById: sara.id }] } } });
      await it({ outingId: o.id })();
      assert.equal(await seen(), null);
      await prisma.outingMember.updateMany({ where: { outingId: o.id, userId: ben.id }, data: { status: "joined" } });
      assert.equal(await seen(), `${tag}/second`);
    });

    await t.test("not a stranger, a follower, or someone who's asked, even on a public account", async () => {
      await her({ account: "public" })();
      assert.equal(await seen(eve.id), null, "stranger");
      await prisma.follow.create({ data: { followerId: eve.id, followeeId: sara.id, status: "accepted" } });
      assert.equal(await seen(eve.id), null, "follower");
      await prisma.friendship.create({ data: { requesterId: eve.id, addresseeId: sara.id, status: "pending" } });
      assert.equal(await seen(eve.id), null, "asked");
    });

    await t.test("deleted", async () => {
      await prisma.cloudPhoto.deleteMany({ where: { userId: sara.id } });
      assert.equal(await seen(), null);
    });
  } finally {
    await prisma.contentReport.deleteMany({ where: { reporter: { displayName: tag } } });
    await prisma.outing.deleteMany({ where: { members: { some: { user: { displayName: tag } } } } });
    await prisma.user.deleteMany({ where: { displayName: tag } });
    await prisma.$disconnect();
  }
});
