import type { Request, Response } from "express";
import type { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";

/**
 * Photos and videos for people who aren't friends. A file can say where and when it was taken, and storage says when it
 * arrived, so a stranger never gets the storage link: they get the file from us with all of that taken out. A file we
 * can't read well enough to be sure about isn't sent.
 */

/** The picture and nothing else. Null when it isn't a JPEG we understand. The app turns photos upright itself, so no orientation is lost. */
export function cleanJpeg(b: Buffer): Buffer | null {
  if (b.length < 4 || b[0] !== 0xff || b[1] !== 0xd8) return null;
  const out: Buffer[] = [b.subarray(0, 2)];
  let i = 2;
  while (i + 4 <= b.length) {
    if (b[i] !== 0xff) return null;
    const m = b[i + 1];
    if (m === 0xff) { i++; continue; }
    if (m === 0xd9) break;
    const size = b.readUInt16BE(i + 2), end = i + 2 + size;
    if (size < 2 || end > b.length) return null;
    const colour = m === 0xe2 && b.toString("latin1", i + 4, i + 15) === "ICC_PROFILE";
    const drop = m === 0xfe || (m >= 0xe1 && m <= 0xef && m !== 0xee && !colour);
    if (!drop) out.push(b.subarray(i, end));
    i = end;
    if (m !== 0xda) continue;
    // The picture's own data, up to the next real marker. What follows the end (a second picture, say) is left out.
    const from = i;
    while (i + 1 < b.length && !(b[i] === 0xff && b[i + 1] !== 0 && !(b[i + 1] >= 0xd0 && b[i + 1] <= 0xd7))) i++;
    out.push(b.subarray(from, i));
    if (i + 1 >= b.length) return null;
  }
  if (out.length < 3) return null;
  return Buffer.concat([...out, Buffer.from([0xff, 0xd9])]);
}

const HOLDS = new Set(["moov", "trak", "mdia", "minf", "stbl", "edts"]);
/** Everything a video needs to play. Any other part is blanked where it stands, so nothing else moves. */
const PLAYS = new Set(["mvhd", "tkhd", "mdhd", "hdlr", "vmhd", "smhd", "dinf", "stsd", "stts", "ctts", "cslg", "stsc", "stsz", "stz2", "stco", "co64", "stss", "stps", "sdtp", "sgpd", "sbgp", "elst", "tref", "tapt"]);

/** Blanks one part's insides in place. False when something in it isn't a picture or sound. */
function cleanParts(b: Buffer, from: number, to: number): boolean {
  for (let i = from; i < to;) {
    if (i + 8 > to) return false;
    const size = b.readUInt32BE(i), type = b.toString("latin1", i + 4, i + 8);
    if (size < 8 || i + size > to) return false;
    if (HOLDS.has(type)) {
      if (!cleanParts(b, i + 8, i + size)) return false;
    } else if (!PLAYS.has(type)) {
      b.write("free", i + 4, "latin1");
      b.fill(0, i + 8, i + size);
    } else if (type === "mvhd" || type === "tkhd" || type === "mdhd") {
      // When it was made and changed.
      const long = b[i + 8] === 1;
      if (size < (long ? 28 : 20)) return false;
      b.fill(0, i + 12, i + 12 + (long ? 16 : 8));
    } else if (type === "hdlr" && i + 20 <= to) {
      const kind = b.toString("latin1", i + 16, i + 20), outer = b.toString("latin1", i + 12, i + 16);
      // A track of notes (places, times) has its words in the picture data, where they can't be blanked.
      if (outer !== "dhlr" && !["vide", "soun", "alis", "url "].includes(kind)) return false;
      if (outer === "mhlr" && kind !== "vide" && kind !== "soun") return false;
    }
    i += size;
  }
  return true;
}

/**
 * The start of an MP4, up to its pictures, with the same length and nothing in it that says where or when. Null when the
 * index isn't at the front (the app always writes it there) or anything comes after the pictures.
 */
export function cleanVideoStart(head: Buffer, total: number): Buffer | null {
  const b = Buffer.from(head);
  let moov = false;
  for (let i = 0; i + 16 <= b.length;) {
    let size = b.readUInt32BE(i);
    const type = b.toString("latin1", i + 4, i + 8);
    if (type === "mdat") {
      if (size === 1) size = Number(b.readBigUInt64BE(i + 8)); else if (size === 0) size = total - i;
      return moov && i + size === total ? b.subarray(0, i + 16) : null;
    }
    if (size < 8 || i + size > b.length) return null;
    if (type === "moov") {
      if (!cleanParts(b, i + 8, i + size)) return null;
      moov = true;
    } else if (type !== "ftyp") {
      b.write("free", i + 4, "latin1");
      b.fill(0, i + 8, i + size);
    }
    i += size;
  }
  return null;
}

export type Reader = (key: string, from: number, to: number) => Promise<{ total: number; body: Readable }>;
const START = 4 * 1024 * 1024, KEPT = 24;
const starts = new Map<string, { head: Buffer; total: number } | null>();

async function whole(r: Readable): Promise<Buffer> {
  const parts: Buffer[] = [];
  for await (const c of r) parts.push(Buffer.from(c as Buffer));
  return Buffer.concat(parts);
}

async function videoStart(key: string, read: Reader) {
  const had = starts.get(key);
  if (had !== undefined) return had;
  const { total, body } = await read(key, 0, START - 1);
  const head = cleanVideoStart(await whole(body), total), found = head && { head, total };
  if (starts.size >= KEPT) starts.delete(starts.keys().next().value!);
  starts.set(key, found);
  return found;
}

/** Whether a stranger can be sent this one, so the app isn't told about a video that won't open. */
export async function canClean(photo: { objectKey: string; contentType: string }, read: Reader): Promise<boolean> {
  if (photo.contentType === "image/jpeg") return true;
  return photo.contentType === "video/mp4" && !!(await videoStart(photo.objectKey, read).catch(() => null));
}

/** Answers with the file, whole or the part the player asked for. */
export async function sendClean(req: Request, res: Response, photo: { objectKey: string; contentType: string }, read: Reader): Promise<void> {
  const gone = () => void res.status(404).json({ error: "That photo isn't there any more." });
  res.set("Cache-Control", "private, max-age=3600").set("X-Content-Type-Options", "nosniff");
  if (photo.contentType === "image/jpeg") {
    const clean = cleanJpeg(await whole((await read(photo.objectKey, 0, 8 * 1024 * 1024)).body));
    if (!clean) return gone();
    // Not res.send: that adds a fingerprint of the file, which is harmless, but `end` says exactly what goes out.
    res.set({ "Content-Type": "image/jpeg", "Content-Length": String(clean.length) }).end(clean);
    return;
  }
  if (photo.contentType !== "video/mp4") return gone();
  const start = await videoStart(photo.objectKey, read);
  if (!start) return gone();
  const { head, total } = start;
  const asked = /^bytes=(\d*)-(\d*)$/.exec(req.get("range") ?? "");
  let from = 0, to = total - 1;
  if (asked && (asked[1] || asked[2])) {
    if (asked[1]) { from = Number(asked[1]); if (asked[2]) to = Math.min(to, Number(asked[2])); }
    else from = Math.max(0, total - Number(asked[2]));
    if (from > to) return void res.status(416).set("Content-Range", `bytes */${total}`).end();
    res.status(206).set("Content-Range", `bytes ${from}-${to}/${total}`);
  }
  res.set({ "Content-Type": "video/mp4", "Accept-Ranges": "bytes", "Content-Length": String(to - from + 1) });
  if (from < head.length) res.write(head.subarray(from, to + 1));
  if (to < head.length) return void res.end();
  const rest = await read(photo.objectKey, Math.max(from, head.length), to);
  // Closed halfway is a person scrolling on, not a fault.
  await pipeline(rest.body, res).catch(() => res.destroy());
}
