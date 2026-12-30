/**
 * G1: someone shares a TikTok or a page to Chili. We read the post's caption (TikTok's public oEmbed, or the page's own
 * preview tags; never Instagram's pages, see lib/linkFetch.ts) and pull out the names of places it mentions, so the phone can find them on Apple Maps
 * and add the right one to I want to go. Nothing is stored. The pure parts are separate so tests can load them.
 */
export type LinkKind = "tiktok" | "instagram" | "web";

export function linkKind(raw: string): LinkKind | null {
  let u: URL;
  try { u = new URL(raw); } catch { return null; }
  if (u.protocol !== "https:" && u.protocol !== "http:") return null;
  const h = u.hostname.toLowerCase().replace(/^www\.|^m\./, "");
  if (h === "tiktok.com" || h.endsWith(".tiktok.com")) return "tiktok";
  if (h === "instagram.com" || h === "instagr.am") return "instagram";
  return "web";
}

/** Meta's own sites, which only its API may be asked about. */
export function isMeta(host: string): boolean {
  return /(^|\.)(instagram\.com|instagr\.am|ig\.me|facebook\.com|fb\.com|fb\.me|fb\.watch|threads\.(net|com)|cdninstagram\.com|fbcdn\.net)$/i.test(host);
}

/** A bare address or a name inside our own network: never a page someone shared. */
export function isPrivateHost(host: string): boolean {
  return /^\[|^[\d.]+$|^localhost$|\.(internal|local|localhost)$/i.test(host) || !host.includes(".");
}

const STOP = new Set(["the", "a", "best", "top", "my", "new", "this", "food", "foodie", "eats", "date night", "must try", "hidden gem", "brunch",
  "coffee", "cafe", "café", "bar", "bars", "restaurant", "restaurants", "spot", "spots", "fyp", "foryou", "foryoupage", "viral", "tiktok", "reels"]);

const clean = (s: string) => s.replace(/[\u{1F000}-\u{1FFFF}\u{2600}-\u{27BF}\u{FE0F}]/gu, " ").replace(/\s+/g, " ").trim();

/**
 * Place names in a caption, most likely first:
 * 1. after a pin or "location"/"where" label ("📍 Burnt Ends, Singapore"),
 * 2. "at <Name>" / "@ <Name>" with capitalised words,
 * 3. @handles that look like venues (not people's names), turned into words ("@burntends_sg" -> "burntends").
 */
export function placeNames(caption: string): string[] {
  const out: string[] = [];
  const add = (s: string | undefined) => {
    const n = clean((s ?? "").replace(/[#*_~]+/g, " ")).replace(/[.,;:!?)\]]+$/, "").trim();
    if (n.length < 2 || n.length > 60 || STOP.has(n.toLowerCase())) return;
    if (!out.some((o) => o.toLowerCase() === n.toLowerCase())) out.push(n);
  };
  for (const m of caption.matchAll(/(?:📍|📌|location\s*[:\-]|where\s*[:\-]|address\s*[:\-])\s*([^\n|•#]+)/giu)) {
    const first = m[1].split(/,|\s[-–—]\s/)[0];
    add(first);
  }
  for (const m of caption.matchAll(/\b(?:at|@)\s+((?:[A-Z0-9][\w'’&.-]*\s?){1,5})/gu)) add(m[1]);
  for (const m of caption.matchAll(/@([a-z0-9._]{3,30})/giu)) {
    const handle = m[1].replace(/[._](sg|uk|ldn|nyc|official|bar|cafe|kitchen|restaurant|co)$/i, "").replace(/[._]+/g, " ");
    if (handle.length >= 3) add(handle);
  }
  return out.slice(0, 5);
}

/** The first known city named in the caption, if any (from the guide's city list plus a few big ones). */
export function cityIn(caption: string, cities: string[]): string | null {
  const text = ` ${caption.toLowerCase().replace(/[^\p{L}\s]/gu, " ")} `;
  const known = [...new Set([...cities, "singapore", "london", "new york", "nyc", "paris", "tokyo", "lisbon", "dubai", "sydney", "melbourne", "hong kong", "bangkok", "bali", "seoul", "los angeles", "la", "barcelona", "madrid", "rome", "milan", "berlin", "warsaw", "kraków", "porto", "mexico city", "toronto"])]
    .filter((c) => c.length >= 3 || c === "la").sort((a, b) => b.length - a.length);
  for (const c of known) if (text.includes(` ${c} `)) return c === "nyc" ? "New York" : c === "la" ? "Los Angeles" : c.replace(/\b\p{L}/gu, (x) => x.toUpperCase());
  return null;
}

/** Reads `og:title`/`og:description` (or <title>) out of a page's HTML. */
export function previewText(html: string): { title: string; description: string; image: string | null } {
  const meta = (prop: string) => {
    const m = new RegExp(`<meta[^>]+(?:property|name)=["']${prop}["'][^>]*content=["']([^"']*)["']`, "i").exec(html)
      ?? new RegExp(`<meta[^>]+content=["']([^"']*)["'][^>]*(?:property|name)=["']${prop}["']`, "i").exec(html);
    return m ? decode(m[1]) : "";
  };
  const title = meta("og:title") || decode(/<title>([^<]*)<\/title>/i.exec(html)?.[1] ?? "");
  return { title, description: meta("og:description") || meta("description"), image: meta("og:image") || null };
}

const decode = (s: string) => s.replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#39;|&#x27;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
  .replace(/&#(\d+);/g, (_m, d) => String.fromCodePoint(Number(d)));
