import { X509Certificate } from "node:crypto";
import { compactVerify, importX509 } from "jose";

/**
 * Reads what the App Store signed: a StoreKit 2 transaction the app sends, or a server notification. Each is a JWS
 * carrying its own certificate chain, which has to lead to Apple's root and be marked for App Store receipts.
 */
// Apple Root CA - G3 (apple.com/certificateauthority), by SHA-256.
const APPLE_ROOT = "63:34:3A:BF:B8:9A:6A:03:EB:B5:7E:9B:3F:5F:A7:BE:7C:4F:5C:75:6F:30:17:B3:A8:C4:88:C3:65:3E:91:79";
// DER of the marker extensions: 1.2.840.113635.100.6.11.1 (receipt signing) and 1.2.840.113635.100.6.2.1 (WWDR).
const LEAF_OID = Buffer.from("060a2a864886f76364060b01", "hex");
const WWDR_OID = Buffer.from("060a2a864886f76364060201", "hex");

/** Bought once, kept for good. Apple gives it no end date, so it gets one nobody will reach. */
export const PRO_LIFETIME = "com.adityavaidya.chili.pro.lifetime";
export const FOR_GOOD = new Date("2999-01-01T00:00:00Z");
export const PRO_PRODUCTS = ["com.adityavaidya.chili.pro.yearly", "com.adityavaidya.chili.pro.monthly", PRO_LIFETIME];

export async function readAppleJws(jws: string, root = APPLE_ROOT): Promise<Record<string, unknown>> {
  const header = JSON.parse(Buffer.from(jws.split(".")[0] ?? "", "base64url").toString("utf8")) as { alg?: string; x5c?: unknown };
  if (header.alg !== "ES256" || !Array.isArray(header.x5c) || header.x5c.length !== 3) throw new Error("Not signed by the App Store.");
  const [leaf, mid, top] = header.x5c.map((c) => new X509Certificate(Buffer.from(String(c), "base64")));
  const now = Date.now();
  const dated = [leaf, mid, top].every((c) => Date.parse(c.validFrom) <= now && now <= Date.parse(c.validTo));
  const chained = leaf.checkIssued(mid) && leaf.verify(mid.publicKey) && mid.checkIssued(top) && mid.verify(top.publicKey) && mid.ca && top.ca;
  if (!dated || !chained || top.fingerprint256 !== root || !leaf.raw.includes(LEAF_OID) || !mid.raw.includes(WWDR_OID)) {
    throw new Error("Not signed by the App Store.");
  }
  const { payload } = await compactVerify(jws, await importX509(leaf.toString(), "ES256"), { algorithms: ["ES256"] });
  return JSON.parse(Buffer.from(payload).toString("utf8")) as Record<string, unknown>;
}

export type ProTransaction = {
  originalId: string; productId: string; expiresAt: Date; revokedAt: Date | null; signedAt: Date;
  trial: boolean; priceMilli: number | null; currency: string | null; sandbox: boolean;
  /** When the subscription first began, and when this stretch of it was bought. */
  startedAt?: Date | null; boughtAt?: Date | null;
};

/** A Chili Pro transaction out of a verified payload, or null when it's for something else. */
export function proTransaction(p: Record<string, unknown>, bundleId: string): ProTransaction | null {
  const time = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? new Date(v) : null);
  const expiresAt = p.productId === PRO_LIFETIME ? FOR_GOOD : time(p.expiresDate), signedAt = time(p.signedDate);
  if (p.bundleId !== bundleId || typeof p.productId !== "string" || !PRO_PRODUCTS.includes(p.productId)) return null;
  if (typeof p.originalTransactionId !== "string" || !expiresAt || !signedAt) return null;
  return {
    originalId: p.originalTransactionId, productId: p.productId, expiresAt, signedAt, revokedAt: time(p.revocationDate),
    trial: p.offerDiscountType === "FREE_TRIAL",
    priceMilli: typeof p.price === "number" && Number.isInteger(p.price) ? p.price : null,
    currency: typeof p.currency === "string" ? p.currency.slice(0, 3) : null,
    sandbox: p.environment !== "Production",
    startedAt: time(p.originalPurchaseDate), boughtAt: time(p.purchaseDate),
  };
}

export const isPro = (u: { proUntil?: Date | null }, now = Date.now()) => Boolean(u.proUntil && u.proUntil.getTime() > now);
