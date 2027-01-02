import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { Readable } from "node:stream";
import test from "node:test";
import express from "express";
import { canClean, cleanJpeg, cleanVideoStart, sendClean, type Reader } from "../server/src/lib/cleanMedia.ts";
import { mask, unmask } from "../server/src/lib/mask.ts";

// What people who aren't friends are sent: no place, no time, still a working picture and video.
// The two files were made with a place (Dubai) and a day (13 December 2026) written into them.
const photo = readFileSync(new URL("./media/dated.jpg", import.meta.url)), video = readFileSync(new URL("./media/dated.mp4", import.meta.url));
const TELLS = /2026|Exif|GPS|25\.2|\+25|location|com\.apple|DateTime|Lavf/;
const reader = (b: Buffer): Reader => async (_key, from, to) => ({ total: b.length, body: Readable.from([b.subarray(from, to + 1)]) });

test("a photo loses its place, its time and everything after its end", () => {
  assert.match(photo.toString("latin1"), TELLS);
  const clean = cleanJpeg(Buffer.concat([photo, Buffer.from("2026 trailing")]))!;
  assert.doesNotMatch(clean.toString("latin1"), TELLS);
  assert.deepEqual([clean[0], clean[1], clean.at(-2), clean.at(-1)], [0xff, 0xd8, 0xff, 0xd9]);
  assert.ok(clean.length > photo.length * 0.5);
  assert.equal(cleanJpeg(Buffer.from("not a picture")), null);
  assert.equal(cleanJpeg(photo.subarray(0, photo.length / 2)), null);
});

test("a video's place and times are blanked and nothing moves", () => {
  assert.match(video.toString("latin1"), /\+25\.2/);
  const head = cleanVideoStart(video, video.length)!, whole = Buffer.concat([head, video.subarray(head.length)]);
  assert.equal(whole.length, video.length);
  assert.doesNotMatch(head.toString("latin1"), TELLS);
  for (const box of ["mvhd", "tkhd", "mdhd"]) {
    for (let i = head.indexOf(box); i >= 0; i = head.indexOf(box, i + 4)) assert.ok(head.subarray(i + 8, i + 16).every((x) => x === 0), `${box} says when`);
  }
  // Index at the end, or cut short: not sent at all.
  assert.equal(cleanVideoStart(video, video.length + 5), null);
  assert.equal(cleanVideoStart(video.subarray(0, 200), video.length), null);
});

test("a video with a track of notes isn't sent", async () => {
  const odd = Buffer.from(video), at = odd.indexOf("soun");
  odd.write("meta", at, "latin1");
  assert.equal(cleanVideoStart(odd, odd.length), null);
  assert.equal(await canClean({ objectKey: "odd", contentType: "video/mp4" }, reader(odd)), false);
  assert.equal(await canClean({ objectKey: "h", contentType: "image/heic" }, reader(photo)), false);
});

test("sent whole or in the parts a player asks for, with nothing in the headers", async () => {
  const app = express();
  app.get("/v", (req, res) => sendClean(req as never, res as never, { objectKey: "v", contentType: "video/mp4" }, reader(video)));
  app.get("/p", (req, res) => sendClean(req as never, res as never, { objectKey: "p", contentType: "image/jpeg" }, reader(photo)));
  const server = app.listen(0);
  await new Promise((ok) => server.once("listening", ok));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  try {
    const all = await fetch(`${base}/v`), whole = Buffer.from(await all.arrayBuffer());
    assert.equal(all.status, 200);
    assert.equal(whole.length, video.length);
    assert.doesNotMatch(whole.subarray(0, 3000).toString("latin1"), TELLS);
    for (const h of ["last-modified", "etag"]) assert.equal(all.headers.get(h), null);
    const n = video.length;
    for (const [range, from, to] of [["bytes=0-1", 0, 1], [`bytes=10-${n - 1}`, 10, n - 1], [`bytes=${n - 50}-`, n - 50, n - 1], ["bytes=-20", n - 20, n - 1], ["bytes=100-9999999", 100, n - 1]] as const) {
      const part = await fetch(`${base}/v`, { headers: { range } });
      assert.equal(part.status, 206);
      assert.equal(part.headers.get("content-range"), `bytes ${from}-${to}/${n}`);
      assert.deepEqual(Buffer.from(await part.arrayBuffer()), whole.subarray(from, to + 1), range);
    }
    assert.equal((await fetch(`${base}/v`, { headers: { range: `bytes=${n}-` } })).status, 416);
    const p = await fetch(`${base}/p`);
    assert.equal(p.headers.get("etag"), null);
    assert.doesNotMatch(Buffer.from(await p.arrayBuffer()).toString("latin1"), TELLS);
  } finally { server.closeAllConnections(); server.close(); }
});

test("an id comes back from its mask, and nothing else does", () => {
  const id = "cmjq0a1b2000008l4h2x9c3de", m = mask(id);
  assert.equal(unmask(m), id);
  assert.equal(mask(id), m);
  assert.ok(!m.includes(id.slice(0, 9)));
  assert.match(m, /^[\w~-]+$/);
  assert.equal(unmask(id), id);
  assert.notEqual(unmask(`${m.slice(0, -2)}AA`), id);
});
