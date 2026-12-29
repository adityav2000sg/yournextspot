import { Router, type Request, type Response } from "express";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import forge from "node-forge";
import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { archetypeFor, cardFor, timeZoneFor } from "../lib/archetypeData.js";
import { readMask, renderStrip, type Mask } from "../lib/cardArt.js";
import { canLetter, letteredPoster } from "../lib/cardFace.js";
import { colourFor, finishFor, isLight, rgb, type CardColour, type RGB } from "../lib/cardColours.js";
import { CARD_2 } from "../lib/cardColours2.js";
import { EDITION_SIZE, editionNumber } from "../lib/foundingCreators.js";
import { brandKey } from "../lib/placeMatch.js";

/**
 * The Chili card for Apple Wallet: your eating type's finish (the Chili C as a twist of light in its colour,
 * covering the whole card on iOS 27, a band on older iPhones), your type on the front, your go-to and when you
 * usually go out, the rest on the back with your friend code and invite link. No QR: the iOS 27 poster puts it
 * mid-card, through the art. Never your photo.
 * The app re-downloads it when your numbers change and swaps it in place (same serial), so no pass web service.
 * Signing needs a Pass Type ID certificate: PASS_CERT_P12 (base64) and PASS_CERT_PASSWORD. Mounted under /native.
 */
export const walletPassRouter = Router();

const me = (req: Request) => (req as Request & { auth: AuthPayload }).auth;
const assets = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets/pass");
// logo is the store card's (iOS 26 and earlier); primaryLogo is the iOS 27 poster's own slot, top left, 30 pt tall.
const IMAGES = ["icon", "logo", "primaryLogo"].flatMap((n) => [`${n}.png`, `${n}@2x.png`, `${n}@3x.png`]);

/** The member number on the Passport card ("No. 4798"), worked out the same way the app does, so both agree. */
export function memberNumber(userId: string): string {
  let n = 7;
  for (const ch of userId) n = (n * 31 + (ch.codePointAt(0) ?? 0)) % 10_000;
  return `No. ${String(n).padStart(4, "0")}`;
}

let mark: Mask | null | undefined;
function markMask(): Mask | null {
  if (mark !== undefined) return mark;
  try { mark = readMask(fs.readFileSync(path.join(assets, "mark.alpha"))); } catch { mark = null; }
  return mark;
}

/**
 * Each eating type's art, cached: there are only 15. The poster (iOS 27 and later) is the whole face of the card;
 * the strip (older iPhones) is the band under the header, fading into the card colour. A type with no drawn art
 * falls back to the pressed-mark strip in its colour.
 */
const art = new Map<string, [string, Buffer][]>();
function artFiles(typeKey: string, folder = "cards"): [string, Buffer][] {
  const hit = art.get(`${folder}/${typeKey}`);
  if (hit) return hit;
  const dir = path.join(assets, folder);
  const read = (kind: string, sc: number) => {
    const f = path.join(dir, `${typeKey}-${kind}@${sc}x.png`);
    return fs.existsSync(f) ? fs.readFileSync(f) : null;
  };
  const files: [string, Buffer][] = [];
  for (const sc of [2, 3]) {
    const poster = read("poster", sc), strip = read("strip", sc);
    if (poster) files.push([`artwork@${sc}x.png`, poster]);
    if (strip) files.push([`strip@${sc}x.png`, strip]);
  }
  if (!files.some(([n]) => n.startsWith("strip"))) {
    const c = colourFor(typeKey).bg;
    files.push(...[1, 2, 3].map((sc): [string, Buffer] => [sc === 1 ? "strip.png" : `strip@${sc}x.png`, renderStrip(sc, c, markMask())]));
  }
  art.set(`${folder}/${typeKey}`, files);
  return files;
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

/** Your eating type, for the app (Passport and Profile). ?tz=<IANA zone> sets which weekday "Usually out" uses. */
walletPassRouter.get("/me/archetype", requireAuth, async (req, res) => {
  const userId = me(req).userId;
  const { a, spots, cities, creds } = await archetypeFor(userId, await timeZoneFor(userId, req.query.tz));
  const user = await prisma.user.findUnique({ where: { id: userId }, select: { proUntil: true, cardFinish: true } });
  res.json({
    key: a.key, title: a.title, line: a.line, mix: a.mix, peak: a.peak, goTo: a.goTo, usual: a.usual, facts: a.facts, spots, cities,
    // Titles the best-of lists earned them, strongest first: part of the type's description, not a section.
    creds,
    card: cardFor(finishFor(user, a.key)),
  });
});

type Lettering = { name: string; corner: string; ink: RGB };
/** Zips, signs and sends a pass. "words" go into the poster art itself. Light cards get the ink logo. */
async function sendPass(res: Response, pass: object, bg: RGB, key: string, dir: "cards" | "cards-2", words?: Lettering, ticket = false) {
  try {
    const files: [string, Buffer][] = [["pass.json", Buffer.from(JSON.stringify(pass))]];
    for (const f of IMAGES) {
      // Light cards (Spark, Mimosa, Opal) get the ink logo; the cream one would vanish.
      const src = isLight(bg) ? f.replace(/^(logo|primaryLogo)(?=[.@])/, "$1-dark") : f;
      // The new card has its own one-ink logo, the same drawing the app uses.
      const own = path.join(assets, dir, src), p = fs.existsSync(own) ? own : path.join(assets, src);
      if (fs.existsSync(p)) files.push([f, fs.readFileSync(p)]);
    }
    files.push(...artFiles(key, dir).map(([n, d]): [string, Buffer] => [n, words && n.startsWith("artwork") ? letteredPoster(d, words.name, words.corner, words.ink) : d]));
    if (ticket) for (const f of files) if (f[0].startsWith("strip")) { f[0] = f[0].replace("strip", "background"); f[1] = artFiles(key, dir).find(([n]) => n === f[0].replace("background", "artwork"))![1]; }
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
}

/**
 * The front of the one Chili card, made for what Wallet does with it (measured, because Apple documents only part):
 * - iOS 27 always lays its own panel over the bottom quarter of the art. Its title is the only field in a good font;
 *   every other value comes out in a typewriter face. So the panel holds the title alone, and the name and spots are
 *   lettered into the art (lib/cardFace.ts). A name our font can't write stays in Wallet's own fields.
 * - suppressHeaderDarkening takes off the grey shade Wallet lays over the top of the art.
 * - iOS 26 prints primary fields in white across the strip whatever colour the pass asks for, so the store card has none.
 *   It also squeezes secondary and auxiliary fields into one row, so there are only two.
 */
type Front = { corner: string; spots: string; title: string; name: string; back: object[] };
function front2(f: Front, colour: CardColour) {
  const words = canLetter(f.name) ? { name: f.name, corner: f.corner, ink: colour.fg } : undefined;
  const headerFields = [{ key: "spots", value: f.corner }];
  // VoiceOver can't read the lettering in the art, so the back and the description say it too.
  const backFields = [{ key: "who", label: "Name", value: f.name }, { key: "count", label: "Logged", value: f.spots }, ...f.back];
  const pass = {
    description: `Chili card: ${[...new Set([f.title, f.name, f.corner, f.spots])].join(", ")}`,
    backgroundColor: rgb(colour.bg), foregroundColor: rgb(colour.fg), labelColor: rgb(colour.label), footerBackgroundColor: rgb(colour.bg),
    suppressHeaderDarkening: true,
    posterGeneric: {
      headerFields: words ? [] : headerFields,
      primaryFields: [{ key: "type", label: "", value: f.title }],
      footerFields: words ? [] : [{ key: "name", value: f.name }],
      backFields,
    },
    storeCard: { headerFields, primaryFields: [], secondaryFields: [{ key: "kind", label: "Type", value: f.title }, { key: "owner", label: "Name", value: f.name, textAlignment: "PKTextAlignmentRight" }], auxiliaryFields: [], backFields },
  };
  return { pass, words };
}

const SAMPLES: Record<string, string> = { explorer: "The Explorer", street: "The Street Food Purist", newcomer: "The Newcomer", first: "First Edition" };
/** A made-up person's card, to see how Wallet really draws it: /native/pass-sample/first. No account, nobody's data. */
walletPassRouter.get("/pass-sample/:key", async (req, res) => {
  const key = req.params.key;
  if (!env.passCertP12 || !Object.hasOwn(SAMPLES, key)) return res.status(404).json({ error: "No such sample." });
  const c = CARD_2[key], first = key === "first";
  const { pass, words } = front2({
    corner: first ? "The Explorer" : "24 spots", spots: "24 spots", title: SAMPLES[key], name: "Sam Tan",
    back: [{ key: "about", label: "Sample", value: "A sample of the Chili card. You can delete it." }],
  }, c);
  // ?as=ticket: a trial of the other iOS 26 style, which fills the card with a blurred picture.
  const ticket = req.query.as === "ticket";
  const { storeCard, ...rest } = pass;
  const older = ticket ? { eventTicket: { headerFields: storeCard.headerFields, primaryFields: [{ key: "kind", label: "Type", value: SAMPLES[key] }], secondaryFields: [{ key: "owner", label: "Name", value: "Sam Tan" }], auxiliaryFields: [{ key: "from", label: "Since", value: "Mar 2026" }], backFields: [] } } : { storeCard };
  await sendPass(res, {
    formatVersion: 1, passTypeIdentifier: env.passTypeId, teamIdentifier: env.passTeamId, serialNumber: `sample-${key}${ticket ? "-ticket" : ""}`,
    organizationName: "Chili", ...rest, ...older,
  }, c.bg, key, "cards-2", words, ticket);
});

walletPassRouter.get(["/me/pass", "/me/pass/2"], requireAuth, async (req, res) => {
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
  const { a, spots, cities, creds } = await archetypeFor(user.id, await timeZoneFor(user.id, req.query.tz));
  const code = user.friendCode ?? user.inviteCode ?? "";
  const link = code ? `${env.publicWebBase}/invite/${code}` : env.publicWebBase;
  const name = user.displayName?.trim() || "Chili";
  const since = user.createdAt.toLocaleDateString("en-GB", { month: "short", year: "numeric" });
  const goTo = a.goTo || best[0]?.name || "";
  const cityCount = Math.max(cities, spots ? 1 : 0);
  // /me/pass/2 is the one Chili card (from app 1.3.6): four things only. The people with First Edition have two of them,
  // each its own pass, so Wallet can hold either or both: First Edition, and with ?card=type their eating type's.
  const v2 = req.path.endsWith("/2");
  const edition = v2 && req.query.card !== "type" && editionNumber(user) !== null;
  const finish = edition ? "first" : finishFor(user, a.key);
  const colour = v2 ? CARD_2[finish] ?? CARD_2.loyalist : colourFor(finish);
  const spotsText = `${spots} ${spots === 1 ? "spot" : "spots"}`;
  const back = [
    { key: "about", label: a.title, value: a.line + (creds[0] ? ` Also: ${creds[0].title.toLowerCase()}. ${creds[0].fact}` : "") },
    { key: "finish", label: "Your card", value: edition ? `First Edition. Only ${EDITION_SIZE} were made.` : finish === a.key ? `${colour.name}. Every eating type has its own finish; yours changes if your type does.` : `${colour.name}, your pick with Chili Pro.` },
    ...a.facts.map((f, i) => ({ key: `fact${i}`, label: i === 0 ? "Your mix" : "", value: f })),
    ...(best.length ? [{ key: "top", label: "Top spots", value: best.map((b, i) => `${i + 1}. ${b.name} · ${VERDICT[b.verdict]}`).join("\n") }] : []),
    { key: "how", label: "Add me on Chili", value: code ? `My friend code is ${code}. Type it in Friends › Add code, or open ${link}.` : `Open ${link}.` },
    { key: "since", label: "On Chili since", value: since },
    { key: "update", label: "Keeping it fresh", value: "Your type, numbers and card colour update when you open Chili." },
  ];

  const pass = {
    formatVersion: 1,
    passTypeIdentifier: env.passTypeId,
    teamIdentifier: env.passTeamId,
    serialNumber: user.id,
    organizationName: "Chili",
    description: "Chili card",
    // Each eating type has its own card colour.
    backgroundColor: rgb(colour.bg),
    foregroundColor: rgb(colour.fg),
    labelColor: rgb(colour.label),
    footerBackgroundColor: rgb(colour.bg),
    // iOS 27 and later: the poster. The art is the whole face, engraved around the C; the Chili logo sits in its
    // own slot (primaryLogo), so Wallet never crops it with the art. Primary fields (four at most): your type as
    // the big title (no label makes it one), your name right under it, then your go-to (or when you usually go
    // out) and your cities. The footer (the poster shows one) is the member number and since when. Field keys are
    // unique across the pass, so nothing here repeats a back field's key.
    posterGeneric: {
      headerFields: [{ key: "spots", label: spots === 1 ? "Spot" : "Spots", value: spots }],
      primaryFields: [
        { key: "type", label: "", value: a.title },
        { key: "name", label: "", value: name },
        ...(goTo ? [{ key: "goto", label: "Go-to", value: goTo }] : a.peak ? [{ key: "peak", label: "Usually out", value: a.peak }] : []),
        { key: "cities", label: cityCount === 1 ? "City" : "Cities", value: cityCount },
      ],
      footerFields: [{ key: "number", value: `${memberNumber(user.id)} · Since ${since}` }],
      additionalInfoFields: goTo && a.peak ? [{ key: "peak", label: "Usually out", value: a.peak }] : [],
      backFields: back,
    },
    // iOS 26 and earlier keep the store card, with the art as its strip.
    storeCard: {
      headerFields: [{ key: "spots", label: spots === 1 ? "Spot" : "Spots", value: spots }],
      primaryFields: [{ key: "type", label: "Your type", value: a.title }],
      secondaryFields: [
        { key: "name", label: "Member", value: name },
        { key: "cities", label: cityCount === 1 ? "City" : "Cities", value: cityCount, textAlignment: "PKTextAlignmentRight" },
      ],
      auxiliaryFields: [
        ...(goTo ? [{ key: "goto", label: "Go-to", value: goTo }] : []),
        a.peak
          ? { key: "peak", label: "Usually out", value: a.peak, textAlignment: goTo ? "PKTextAlignmentRight" : "PKTextAlignmentLeft" }
          : { key: "since", label: "Since", value: since, textAlignment: goTo ? "PKTextAlignmentRight" : "PKTextAlignmentLeft" },
      ],
      backFields: back,
    },
    // No barcode: on the iOS 27 poster Wallet always draws it mid-card, straight through the art. The friend
    // code and link are on the back.
    sharingProhibited: false,
  };

  if (!v2) return sendPass(res, pass, colour.bg, finish, "cards");
  const title = edition ? "First Edition" : a.title;
  const f = front2({
    corner: edition ? a.title : spotsText, spots: spotsText, title, name, back,
  }, colour);
  await sendPass(res, { ...pass, ...f.pass, ...(edition ? { serialNumber: `${user.id}-first` } : {}) }, colour.bg, finish, "cards-2", f.words);
});
