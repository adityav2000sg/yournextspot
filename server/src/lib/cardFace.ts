import path from "node:path";
import { fileURLToPath } from "node:url";
import { Resvg } from "@resvg/resvg-js";
import type { RGB } from "./cardColours.js";

/**
 * The owner's name and spots, set into the art of the Wallet poster in our own font. Wallet prints every field but the
 * title in a typewriter face and gives no way to change it, so the words that must look right are part of the picture.
 * Measured in iOS 27 Wallet, in points of the 358 x 448 artwork: x 19 to 339 shows, the logo's ink is y 11 to 33, and
 * Wallet's margin is 12 pt. The two lines share the logo's top and bottom.
 */
const FONT = path.join(path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets"), "bricolage-semibold.ttf");
const W = 358, H = 448, RIGHT = 327, ROOM = 225, SIZE = 12;

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);
const font = { fontFiles: [FONT], loadSystemFonts: false, defaultFontFamily: "Bricolage Grotesque" };
const line = (s: string, y: number, size: number, fill: string) =>
  `<text x="${RIGHT}" y="${y}" text-anchor="end" font-family="Bricolage Grotesque" font-weight="600" font-size="${size}" fill="${fill}">${esc(s)}</text>`;
const svg = (body: string, w = W, h = H) => `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${W} ${H}">${body}</svg>`;

/** Whether our font has every letter of this (its own coverage: Latin, Vietnamese included). Anything else goes in Wallet's own fields. */
export const canLetter = (s: string) =>
  /^[\u0020-\u007e\u00a0-\u00a3\u00a5-\u00ac\u00ae-\u0107\u010a-\u0113\u0116-\u011b\u011e-\u0123\u0126-\u012b\u012e-\u0133\u0136\u0137\u0139-\u013e\u0141-\u0148\u014a-\u014d\u0150-\u015b\u015e-\u0161\u0164\u0165\u0168-\u017e\u0218-\u021b\u1e80-\u1e85\u1ea0-\u1ef9\u2013\u2014\u2018-\u201a\u201c-\u201e]+$/.test(s);

function width(s: string, size: number): number {
  return new Resvg(svg(line(s, 20, size, "#000")), { font }).getBBox()?.width ?? 0;
}

/** A name that fits beside the logo: whole if it can be, a little smaller if that is enough, else cut with an ellipsis. */
function fit(name: string): { text: string; size: number } {
  const w = width(name, SIZE);
  if (w <= ROOM) return { text: name, size: SIZE };
  if (w * (10 / SIZE) <= ROOM) return { text: name, size: Math.floor((SIZE * ROOM * 10) / w) / 10 };
  let cut = [...name].slice(0, Math.floor(([...name].length * ROOM * SIZE) / (w * 10)) - 3).join("").trimEnd();
  while (cut.length > 1 && width(`${cut}…`, 10) > ROOM) cut = cut.slice(0, -1).trimEnd();
  return { text: `${cut}…`, size: 10 };
}

/** The poster art with the two lines on it, at the art's own size. */
export function letteredPoster(art: Buffer, name: string, spots: string, ink: RGB): Buffer {
  // PNG keeps its size in the header: width at byte 16, height at byte 20.
  const w = art.readUInt32BE(16), h = art.readUInt32BE(20), fill = `rgb(${ink.join(",")})`, n = fit(name);
  const body = `<image href="data:image/png;base64,${art.toString("base64")}" width="${W}" height="${H}"/>${line(n.text, 19.6, n.size, fill)}${line(spots, 33, SIZE, fill)}`;
  return Buffer.from(new Resvg(svg(body, w, h), { font }).render().asPng());
}
