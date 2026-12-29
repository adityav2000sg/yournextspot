import path from "node:path";
import fs from "node:fs";
import { fileURLToPath } from "node:url";
import QRCode from "qrcode";
import { Resvg } from "@resvg/resvg-js";

/**
 * G4 "Loved on Chili": the window sticker and the Instagram story a venue can post when Chili people love it.
 * Drawn as SVG (sharp at any print size) and turned into PNG with resvg for Instagram. Bricolage from our assets,
 * so it looks the same on any server, no system fonts needed.
 */
const assets = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../assets");
const FONT = path.join(assets, "bricolage-semibold.ttf");

const ICON = path.join(assets, "app-icon.jpg");
let iconData: string | null = null;
/** The app icon as a data URI, in a rounded square at x,y. Empty if the file is missing. */
function icon(x: number, y: number, size: number): string {
  iconData ??= fs.existsSync(ICON) ? `data:image/jpeg;base64,${fs.readFileSync(ICON).toString("base64")}` : "";
  if (!iconData) return "";
  const r = size * 0.225;
  return `<clipPath id="ic"><rect x="${x}" y="${y}" width="${size}" height="${size}" rx="${r}"/></clipPath><image href="${iconData}" x="${x}" y="${y}" width="${size}" height="${size}" clip-path="url(#ic)"/>`;
}

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

/** A QR code as SVG squares, `size` px wide, starting at x,y. */
function qr(url: string, x: number, y: number, size: number, fg: string): string {
  const q = QRCode.create(url, { errorCorrectionLevel: "M" });
  const n = q.modules.size;
  const cell = size / n;
  let d = "";
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) {
    if (q.modules.get(r, c)) d += `M${(x + c * cell).toFixed(2)} ${(y + r * cell).toFixed(2)}h${cell.toFixed(2)}v${cell.toFixed(2)}h-${cell.toFixed(2)}z`;
  }
  return `<path d="${d}" fill="${fg}"/>`;
}

/** Splits a venue name over at most two lines of about `max` characters. */
export function nameLines(name: string, max = 16): string[] {
  const words = name.trim().split(/\s+/);
  const lines: string[] = [""];
  for (const w of words) {
    const cur = lines[lines.length - 1];
    if (!cur) lines[lines.length - 1] = w;
    else if ((cur + " " + w).length <= max || lines.length === 2) lines[lines.length - 1] = cur + " " + w;
    else lines.push(w);
  }
  return lines.map((l) => (l.length > max + 6 ? `${l.slice(0, max + 4)}...` : l));
}

export type StickerInput = { name: string; city: string | null; obsessed: number; url: string };

/** Window sticker, 1200 x 1200 (square, prints well at 10 cm). */
export function stickerSvg(s: StickerInput): string {
  const lines = nameLines(s.name, 14);
  const nameSize = lines.length > 1 ? 104 : 124;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="1200" viewBox="0 0 1200 1200">
<defs><radialGradient id="g" cx="50%" cy="0%" r="90%"><stop offset="0" stop-color="#B3172B"/><stop offset="1" stop-color="#5E0A15"/></radialGradient></defs>
<rect width="1200" height="1200" rx="120" fill="url(#g)"/>
<rect x="36" y="36" width="1128" height="1128" rx="96" fill="none" stroke="#FFE9D6" stroke-opacity=".35" stroke-width="4"/>
${icon(960, 110, 140)}
<text x="100" y="190" font-family="Bricolage Grotesque" font-size="54" fill="#FFB08A">Loved on Chili</text>
${lines.map((l, i) => `<text x="100" y="${330 + i * (nameSize + 6)}" font-family="Bricolage Grotesque" font-size="${nameSize}" fill="#FFF5EA">${esc(l)}</text>`).join("\n")}
<text x="100" y="${330 + lines.length * (nameSize + 6) + 30}" font-family="Bricolage Grotesque" font-size="46" fill="#FFE9D6" fill-opacity=".8">${s.obsessed} people called it Obsessed${s.city ? ` · ${esc(s.city)}` : ""}</text>
<rect x="100" y="760" width="340" height="340" rx="28" fill="#FFF5EA"/>
${qr(s.url, 120, 780, 300, "#5E0A15")}
<text x="490" y="900" font-family="Bricolage Grotesque" font-size="50" fill="#FFF5EA">Rate us on Chili</text>
<text x="490" y="966" font-family="Bricolage Grotesque" font-size="38" fill="#FFE9D6" fill-opacity=".75">Free on the App Store</text>
</svg>`;
}

/** Instagram story, 1080 x 1920, with Instagram's top and bottom bars kept clear. */
export function storySvg(s: StickerInput): string {
  const lines = nameLines(s.name, 13);
  const nameSize = lines.length > 1 ? 120 : 140;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="1920" viewBox="0 0 1080 1920">
<defs><radialGradient id="g" cx="50%" cy="10%" r="95%"><stop offset="0" stop-color="#F0433A"/><stop offset=".45" stop-color="#8E0F1E"/><stop offset="1" stop-color="#0B0807"/></radialGradient></defs>
<rect width="1080" height="1920" fill="url(#g)"/>
${icon(90, 250, 120)}
<text x="90" y="460" font-family="Bricolage Grotesque" font-size="60" fill="#FFB08A">Loved on Chili</text>
${lines.map((l, i) => `<text x="90" y="${610 + i * (nameSize + 8)}" font-family="Bricolage Grotesque" font-size="${nameSize}" fill="#FFF5EA">${esc(l)}</text>`).join("\n")}
<text x="90" y="${610 + lines.length * (nameSize + 8) + 40}" font-family="Bricolage Grotesque" font-size="52" fill="#FFE9D6" fill-opacity=".85">${s.obsessed} people called us Obsessed</text>
<rect x="90" y="1180" width="360" height="360" rx="30" fill="#FFF5EA"/>
${qr(s.url, 110, 1200, 320, "#5E0A15")}
<text x="500" y="1330" font-family="Bricolage Grotesque" font-size="54" fill="#FFF5EA">Been here?</text>
<text x="500" y="1400" font-family="Bricolage Grotesque" font-size="44" fill="#FFE9D6" fill-opacity=".8">Rate us on Chili</text>
</svg>`;
}

export function toPng(svg: string): Buffer {
  const r = new Resvg(svg, {
    font: { fontFiles: fs.existsSync(FONT) ? [FONT] : [], loadSystemFonts: false, defaultFontFamily: "Bricolage Grotesque" },
  });
  return r.render().asPng();
}
