import { Router, type Request } from "express";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import forge from "node-forge";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { archetype, type ArchVisit, type Archetype, type Kind } from "../lib/archetype.js";
import { glowsFor, readMask, renderPoster, renderStrip, type Mask } from "../lib/cardArt.js";
import { nextLine, spiceLevel, type SpiceLevel } from "../lib/spice.js";
import { brandKey } from "../lib/placeMatch.js";

/**
 * The Chili card for Apple Wallet, in the spirit of Apple Card: a dark brushed-metal strip with the chili mark
 * pressed in and a colour glow mixed from what you eat (drawn per person), your eating type on the front, your
 * go-to and when you usually go out, the rest on the back, and a QR of your invite link (friend code underneath)
 * so a friend can scan it at the table. Never your photo.
 * The app re-downloads it when your numbers change and swaps it in place (same serial), so no pass web service.
 * Signing needs a Pass Type ID certificate: PASS_CERT_P12 (base64) and PASS_CERT_PASSWORD. Mounted under /native.
 */
export const walletPassRouter = Router();

const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;
const assets = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets/pass");
const IMAGES = ["icon", "logo", "primaryLogo"].flatMap((n) => [`${n}.png`, `${n}@2x.png`, `${n}@3x.png`]);

let mark: Mask | null | undefined;
function markMask(): Mask | null {
  if (mark !== undefined) return mark;
  try { mark = readMask(fs.readFileSync(path.join(assets, "mark.alpha"))); } catch { mark = null; }
  return mark;
}

const r10 = (x: number) => Math.round(x * 10) / 10;
const mixOf = (a: Archetype) => ({ restaurant: r10(a.mix.restaurant), coffee: r10(a.mix.coffee), bar: r10(a.mix.bar) });

/** Strips (iOS 26 and earlier) are drawn per type, level and taste mix (rounded), so most people share a cached one. */
const strips = new Map<string, [string, Buffer][]>();
function stripFiles(a: Archetype, s: SpiceLevel): [string, Buffer][] {
  const m = mixOf(a);
  const k = `${a.key}|${s.index}|${m.restaurant}|${m.coffee}|${m.bar}`;
  const hit = strips.get(k);
  if (hit) return hit;
  const glows = glowsFor(m, a.accent, s.index);
  const files: [string, Buffer][] = [[ "strip.png", renderStrip(1, glows, markMask()) ], [ "strip@2x.png", renderStrip(2, glows, markMask()) ], [ "strip@3x.png", renderStrip(3, glows, markMask()) ]];
  if (strips.size > 200) strips.clear();
  strips.set(k, files);
  return files;
}

/** The full-card poster art (iOS 27 and later): the chili through a thermal camera, as hot as your spice level. */
const posters = new Map<string, [string, Buffer][]>();
function posterFiles(a: Archetype, s: SpiceLevel): [string, Buffer][] {
  const m = mixOf(a);
  const k = `${s.index}|${m.restaurant}|${m.coffee}|${m.bar}`;
  const hit = posters.get(k);
  if (hit) return hit;
  const o = { mix: m, heat: s.heat, level: s.index };
  // 1x and 2x only: the art is soft by design, so Wallet scaling 2x up on 3x phones looks the same and the pass
  // stays well under a megabyte.
  const files: [string, Buffer][] = [["artwork.png", renderPoster(1, o, markMask())], ["artwork@2x.png", renderPoster(2, o, markMask())]];
  if (posters.size >= 24) posters.delete(posters.keys().next().value!);
  posters.set(k, files);
  return files;
}

const ORDER_KEYS = ["order", "The dish", "Your order", "Your poison"];

/** Everything the type needs: this person's visits, with our tags for the places where we have them. */
async function archetypeFor(userId: string): Promise<{ a: Archetype; spots: number; cities: number }> {
  const visits = await prisma.visitEntry.findMany({
    where: { userId },
    select: { customCategory: true, moment: true, verdict: true, city: true, customArea: true, customName: true, applePlaceId: true, visitDate: true, answers: true, spot: { select: { name: true } } },
  });
  const ids = [...new Set(visits.map((v) => v.applePlaceId).filter((x): x is string => !!x))];
  const tags = new Map((await prisma.placeTag.findMany({ where: { key: { in: ids } } })).map((t) => [t.key, t]));
  const rows: ArchVisit[] = visits.map((v) => {
    const name = v.customName ?? v.spot?.name ?? "";
    const t = v.applePlaceId ? tags.get(v.applePlaceId) : undefined;
    const ans = (v.answers ?? {}) as Record<string, unknown>;
    const order = ORDER_KEYS.map((k) => ans[k]).find((x) => typeof x === "string" && x.trim()) as string | undefined;
    return {
      kind: (v.customCategory ?? "restaurant") as Kind, moment: v.moment ?? "", verdict: v.verdict ?? 0, city: v.city ?? "",
      area: v.customArea ?? "", place: `${(v.city ?? "").toLowerCase()}|${brandKey(name)}`, name, date: v.visitDate, order,
      ...(t ? { aesthetic: t.aesthetic, priceTier: t.priceTier, setting: t.setting, hiddenGem: t.vibes.includes("hidden-gem") } : {}),
    };
  });
  return { a: archetype(rows), spots: new Set(rows.map((r) => r.place)).size, cities: new Set(rows.map((r) => r.city).filter(Boolean)).size };
}
const VERDICT = ["", "Never again", "Meh", "Solid", "Would go back", "Obsessed"];

let wwdr: forge.pki.Certificate | null = null;
async function appleWWDR() {
  if (wwdr) return wwdr;
  const r = await fetch("https://www.apple.com/certificateauthority/AppleWWDRCAG4.cer");
  if (!r.ok) throw new Error("Couldn't load Apple's WWDR certificate");
  const der = Buffer.from(await r.arrayBuffer()).toString("binary");
  wwdr = forge.pki.certificateFromAsn1(forge.asn1.fromDer(der));
  return wwdr;
}

function signer() {
  const p12 = forge.pkcs12.pkcs12FromAsn1(
    forge.asn1.fromDer(Buffer.from(env.passCertP12, "base64").toString("binary")),
    env.passCertPassword,
  );
  const cert = p12.getBags({ bagType: forge.pki.oids.certBag })[forge.pki.oids.certBag]?.[0]?.cert;
  const key = (p12.getBags({ bagType: forge.pki.oids.pkcs8ShroudedKeyBag })[forge.pki.oids.pkcs8ShroudedKeyBag]?.[0]
    ?? p12.getBags({ bagType: forge.pki.oids.keyBag })[forge.pki.oids.keyBag]?.[0])?.key;
  if (!cert || !key) throw new Error("Pass certificate is missing its certificate or key");
  return { cert, key };
}

export async function sign(manifest: Buffer) {
  const { cert, key } = signer();
  const p7 = forge.pkcs7.createSignedData();
  p7.content = forge.util.createBuffer(manifest.toString("binary"));
  p7.addCertificate(cert);
  p7.addCertificate(await appleWWDR());
  p7.addSigner({
    key: key as forge.pki.rsa.PrivateKey,
    certificate: cert,
    digestAlgorithm: forge.pki.oids.sha256,
    authenticatedAttributes: [
      { type: forge.pki.oids.contentType, value: forge.pki.oids.data },
      { type: forge.pki.oids.messageDigest },
      { type: forge.pki.oids.signingTime, value: new Date() as unknown as string },
    ],
  });
  p7.sign({ detached: true });
  return Buffer.from(forge.asn1.toDer(p7.toAsn1()).getBytes(), "binary");
}

// ---- A tiny zip writer (stored, no compression): a .pkpass is a zip of a few small files.
const CRC = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
function crc32(b: Buffer) {
  let c = 0xffffffff;
  for (const x of b) c = CRC[(c ^ x) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
export function zip(files: [string, Buffer][]) {
  const parts: Buffer[] = [], central: Buffer[] = [];
  let offset = 0;
  for (const [name, data] of files) {
    const n = Buffer.from(name), crc = crc32(data);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0); local.writeUInt16LE(20, 4); local.writeUInt16LE(0, 6); local.writeUInt16LE(0, 8);
    local.writeUInt32LE(0, 10); local.writeUInt32LE(crc, 14); local.writeUInt32LE(data.length, 18); local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(n.length, 26); local.writeUInt16LE(0, 28);
    parts.push(local, n, data);
    const c = Buffer.alloc(46);
    c.writeUInt32LE(0x02014b50, 0); c.writeUInt16LE(20, 4); c.writeUInt16LE(20, 6); c.writeUInt16LE(0, 8); c.writeUInt16LE(0, 10);
    c.writeUInt32LE(0, 12); c.writeUInt32LE(crc, 16); c.writeUInt32LE(data.length, 20); c.writeUInt32LE(data.length, 24);
    c.writeUInt16LE(n.length, 28); c.writeUInt32LE(offset, 42);
    central.push(c, n);
    offset += 30 + n.length + data.length;
  }
  const cd = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(files.length, 8); end.writeUInt16LE(files.length, 10);
  end.writeUInt32LE(cd.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...parts, cd, end]);
}

/** Your eating type, for the app (Passport and Profile). */
walletPassRouter.get("/me/archetype", requireAuth, async (req, res) => {
  const { a, spots, cities } = await archetypeFor(me(req).userId);
  const s = spiceLevel(spots);
  res.json({
    key: a.key, title: a.title, line: a.line, mix: a.mix, peak: a.peak, goTo: a.goTo, usual: a.usual, facts: a.facts, spots, cities,
    level: { key: s.key, name: s.name, index: s.index, line: s.line, next: s.next, toNext: s.toNext, nextLine: nextLine(s) },
  });
});

walletPassRouter.get("/me/pass", requireAuth, async (req, res) => {
  if (!env.passCertP12) return res.status(503).json({ error: "The Chili card isn't switched on yet." });
  const user = await prisma.user.findUnique({ where: { id: me(req).userId } });
  if (!user) return res.status(401).json({ error: "Account not found." });
  const visits = await prisma.visitEntry.findMany({
    where: { userId: user.id },
    select: { googlePlaceId: true, applePlaceId: true, spotId: true, clientKey: true, city: true, verdict: true, visitDate: true, customName: true, spot: { select: { name: true } } },
    orderBy: { visitDate: "desc" },
  });
  const key = (v: (typeof visits)[number]) => v.googlePlaceId ?? v.applePlaceId ?? v.spotId ?? v.clientKey ?? "";
  const best: { name: string; verdict: number }[] = [];
  const seen = new Set<string>();
  for (const v of [...visits].sort((a, b) => (b.verdict ?? 0) - (a.verdict ?? 0))) {
    const name = v.customName ?? v.spot?.name;
    if (!name || seen.has(key(v)) || seen.has(brandKey(name)) || (v.verdict ?? 0) < 4) continue;
    seen.add(key(v)); seen.add(brandKey(name));
    best.push({ name, verdict: v.verdict ?? 0 });
    if (best.length === 3) break;
  }
  const { a, spots, cities } = await archetypeFor(user.id);
  const code = user.friendCode ?? user.inviteCode ?? "";
  const link = code ? `${env.publicWebBase}/invite/${code}` : env.publicWebBase;
  const name = user.displayName?.trim() || "Chili";
  const since = user.createdAt.toLocaleDateString("en-GB", { month: "short", year: "numeric" });
  const goTo = a.goTo || best[0]?.name || "";
  const level = spiceLevel(spots);
  const back = [
    { key: "about", label: a.title, value: a.line },
    { key: "level", label: `Spice level: ${level.name}`, value: level.next ? `${level.line} ${nextLine(level)}` : level.line },
    ...a.facts.map((f, i) => ({ key: `fact${i}`, label: i === 0 ? "Your mix" : "", value: f })),
    ...(best.length ? [{ key: "top", label: "Top spots", value: best.map((b, i) => `${i + 1}. ${b.name} · ${VERDICT[b.verdict]}`).join("\n") }] : []),
    { key: "how", label: "Add me on Chili", value: `Scan the code on the front, or open ${link}. Or type ${code || "my friend code"} in Friends › Add code.` },
    { key: "since", label: "On Chili since", value: since },
    { key: "update", label: "Keeping it fresh", value: "Your type, level, numbers and colours update when you open Chili." },
  ];

  const pass = {
    formatVersion: 1,
    passTypeIdentifier: env.passTypeId,
    teamIdentifier: env.passTeamId,
    serialNumber: user.id,
    organizationName: "Chili",
    description: "Chili card",
    // Near-black wine, so the strip's glow reads like light on dark metal.
    backgroundColor: "rgb(24, 6, 10)",
    foregroundColor: "rgb(255, 245, 234)",
    labelColor: "rgb(214, 168, 156)",
    // iOS 27 and later show the poster: the whole face is the art, with the essentials over it.
    footerBackgroundColor: "rgb(24, 6, 10)",
    posterGeneric: {
      headerFields: [{ key: "spots", label: spots === 1 ? "Spot" : "Spots", value: spots }],
      primaryFields: [
        { key: "type", label: "Your type", value: a.title },
        { key: "level", label: "Spice level", value: level.name },
      ],
      footerFields: [{ key: "name", label: "Member", value: name }],
      additionalInfoFields: [
        ...(goTo ? [{ key: "goto", label: "Go-to", value: goTo }] : []),
        ...(a.peak ? [{ key: "peak", label: "Usually out", value: a.peak }] : []),
        { key: "cities", label: cities === 1 ? "City" : "Cities", value: Math.max(cities, spots ? 1 : 0) },
        ...(level.next ? [{ key: "next", label: "Next level", value: nextLine(level) }] : []),
      ],
      backFields: back,
    },
    // iOS 26 and earlier keep the store card with the strip.
    storeCard: {
      headerFields: [
        { key: "level", label: "Spice level", value: level.name },
        { key: "spots", label: spots === 1 ? "Spot" : "Spots", value: spots },
      ],
      primaryFields: [{ key: "type", label: "Your type", value: a.title }],
      secondaryFields: [
        { key: "name", label: "Member", value: name },
        { key: "cities", label: cities === 1 ? "City" : "Cities", value: Math.max(cities, spots ? 1 : 0), textAlignment: "PKTextAlignmentRight" },
      ],
      auxiliaryFields: [
        ...(goTo ? [{ key: "goto", label: "Go-to", value: goTo }] : []),
        a.peak
          ? { key: "peak", label: "Usually out", value: a.peak, textAlignment: goTo ? "PKTextAlignmentRight" : "PKTextAlignmentLeft" }
          : { key: "since", label: "Since", value: since, textAlignment: goTo ? "PKTextAlignmentRight" : "PKTextAlignmentLeft" },
      ],
      backFields: back,
    },
    barcodes: [{ format: "PKBarcodeFormatQR", message: link, messageEncoding: "iso-8859-1", altText: code || undefined }],
    sharingProhibited: false,
  };

  try {
    const files: [string, Buffer][] = [["pass.json", Buffer.from(JSON.stringify(pass))]];
    for (const f of IMAGES) {
      const p = path.join(assets, f);
      if (fs.existsSync(p)) files.push([f, fs.readFileSync(p)]);
    }
    files.push(...stripFiles(a, level), ...posterFiles(a, level));
    const manifest: Record<string, string> = {};
    for (const [n, d] of files) manifest[n] = crypto.createHash("sha1").update(d).digest("hex");
    const manifestBuf = Buffer.from(JSON.stringify(manifest));
    files.push(["manifest.json", manifestBuf], ["signature", await sign(manifestBuf)]);
    res.set("Content-Type", "application/vnd.apple.pkpass");
    res.set("Content-Disposition", 'attachment; filename="chili.pkpass"');
    res.set("Cache-Control", "no-store");
    res.send(zip(files));
  } catch (e) {
    console.error("wallet pass", e instanceof Error ? e.message : e);
    res.status(500).json({ error: "Couldn't make your Chili card right now." });
  }
});
