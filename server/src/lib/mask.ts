import { createCipheriv, createDecipheriv, createHash, createHmac, timingSafeEqual } from "node:crypto";
import { env } from "../env.js";

/**
 * Our ids (cuid) start with the moment the row was made, so a visit's id says when it was logged. People who aren't
 * friends are only told the month, so what they get is this instead: the same id every time, but unreadable. The app
 * sends it back and `unmask` turns it into the real one. Anything that isn't one of ours comes back as it was.
 */
const key = (use: string) => createHash("sha256").update(`mask|${use}|${env.jwtSecret}`).digest();
const PREFIX = "x~";

export function mask(id: string): string {
  const iv = createHmac("sha256", key("mac")).update(id).digest().subarray(0, 16);
  const c = createCipheriv("aes-256-ctr", key("enc"), iv);
  return PREFIX + Buffer.concat([iv, c.update(id, "utf8"), c.final()]).toString("base64url");
}

export function unmask(s: string): string {
  if (!s.startsWith(PREFIX) || s.length > 400) return s;
  const raw = Buffer.from(s.slice(PREFIX.length), "base64url");
  if (raw.length < 17) return s;
  const iv = raw.subarray(0, 16), d = createDecipheriv("aes-256-ctr", key("enc"), iv);
  const id = Buffer.concat([d.update(raw.subarray(16)), d.final()]).toString("utf8");
  const mac = createHmac("sha256", key("mac")).update(id).digest().subarray(0, 16);
  return timingSafeEqual(mac, iv) ? id : s;
}
