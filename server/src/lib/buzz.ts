/**
 * "Talked about": which venues the food press and blogs in each city are writing up right now.
 * Instagram can't be read by apps (Meta's terms), but the spots blowing up there get written up by
 * local food sites within weeks, and those sites publish RSS feeds. Once a week per city we read the
 * new articles' titles and summaries (never the full article) and look for venues we already know in that
 * city (the guides, Chili's picks, places people have logged), keeping only the venue's name and a link back
 * to the article. No AI: Boss keeps Chili free to run (12 Dec 2026), so Gemini is off unless GEMINI_ON=1.
 *
 * Pure helpers live here (feed parsing, matching, scoring) so they can be tested without a database.
 */
import { COMMON_WORDS } from "../data/commonWords.js";

// Same as placeMatch's normName; copied so these helpers load on their own in tests.
const normName = (s: string) =>
  s.toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/&/g, " and ").replace(/[^a-z0-9]+/g, " ").trim();

export type Feed = { name: string; url: string };

/**
 * Food press and blog feeds per city, keyed by the city name Apple Maps gives. Feeds that fail are skipped
 * and shown in /native/recs/buzz/status; BUZZ_FEEDS_JSON (same shape) replaces this list without a deploy.
 */
export const DEFAULT_FEEDS: Record<string, Feed[]> = {
  Singapore: [
    { name: "Eatbook", url: "https://eatbook.sg/feed/" },
    { name: "Seth Lui", url: "https://sethlui.com/feed/" },
    { name: "Daniel Food Diary", url: "https://danielfooddiary.com/feed/" },
    { name: "Miss Tam Chiak", url: "https://www.misstamchiak.com/feed/" },
    { name: "Honeycombers", url: "https://thehoneycombers.com/singapore/feed/" },
  ],
  London: [
    { name: "Hot Dinners", url: "https://www.hot-dinners.com/index.php?format=feed&type=rss" },
    { name: "Eater London", url: "https://london.eater.com/rss/index.xml" },
    { name: "Londonist", url: "https://londonist.com/feed" },
  ],
  Dubai: [
    { name: "What's On", url: "https://whatson.ae/feed" },
    { name: "Time Out Dubai", url: "https://www.timeoutdubai.com/feed" },
    { name: "Curly Tales", url: "https://curlytales.com/feed/" },
  ],
  "New York": [{ name: "Eater NY", url: "https://ny.eater.com/rss/index.xml" }],
  "Los Angeles": [{ name: "Eater LA", url: "https://la.eater.com/rss/index.xml" }],
  "San Francisco": [{ name: "Eater SF", url: "https://sf.eater.com/rss/index.xml" }],
  Chicago: [{ name: "Eater Chicago", url: "https://chicago.eater.com/rss/index.xml" }],
  Miami: [{ name: "Eater Miami", url: "https://miami.eater.com/rss/index.xml" }],
  Mumbai: [{ name: "Curly Tales", url: "https://curlytales.com/feed/" }],
  "New Delhi": [{ name: "Curly Tales", url: "https://curlytales.com/feed/" }],
  Bengaluru: [{ name: "Curly Tales", url: "https://curlytales.com/feed/" }],
};

/** Apple Maps spellings that should share a city's feeds. */
const CITY_ALIASES: Record<string, string> = {
  "new york city": "New York", manhattan: "New York", brooklyn: "New York",
  delhi: "New Delhi", bangalore: "Bengaluru", "city of london": "London", westminster: "London",
};

export function feedsFor(city: string, feeds: Record<string, Feed[]> = DEFAULT_FEEDS): { city: string; feeds: Feed[] } | null {
  const c = city.trim();
  if (!c) return null;
  const direct = Object.keys(feeds).find((k) => k.toLowerCase() === c.toLowerCase());
  const key = direct ?? CITY_ALIASES[c.toLowerCase()];
  return key && feeds[key] ? { city: key, feeds: feeds[key] } : null;
}

export type FeedItem = { title: string; url: string; summary: string; published: Date | null };

const ENTITIES: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " ", hellip: "…", rsquo: "’", lsquo: "‘", rdquo: "”", ldquo: "“", ndash: "–", mdash: "—" };

export function plainText(s: string): string {
  return s
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1")
    .replace(/&lt;/gi, "<").replace(/&gt;/gi, ">")   // escaped HTML in Atom summaries
    .replace(/<(script|style)[\s\S]*?<\/\1>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&([a-z]+);/gi, (m, n) => ENTITIES[n.toLowerCase()] ?? m)
    .replace(/\s+/g, " ")
    .trim();
}

function tag(block: string, name: string): string | null {
  const m = block.match(new RegExp(`<${name}(?:\\s[^>]*)?>([\\s\\S]*?)<\\/${name}>`, "i"));
  return m ? m[1] : null;
}

/** RSS 2.0 <item>s and Atom <entry>s: title, link, a short summary and the date. */
export function parseFeed(xml: string): FeedItem[] {
  const out: FeedItem[] = [];
  const blocks = xml.match(/<item[\s>][\s\S]*?<\/item>/gi) ?? xml.match(/<entry[\s>][\s\S]*?<\/entry>/gi) ?? [];
  for (const b of blocks) {
    const title = plainText(tag(b, "title") ?? "");
    let url = plainText(tag(b, "link") ?? "");
    if (!url) {
      const atom = b.match(/<link[^>]*rel=["']alternate["'][^>]*href=["']([^"']+)["']/i) ?? b.match(/<link[^>]*href=["']([^"']+)["']/i);
      url = atom ? atom[1] : "";
    }
    if (!url) url = plainText(tag(b, "guid") ?? "");
    const summary = plainText(tag(b, "description") ?? tag(b, "summary") ?? tag(b, "content") ?? "").slice(0, 600);
    const when = plainText(tag(b, "pubDate") ?? tag(b, "published") ?? tag(b, "updated") ?? tag(b, "dc:date") ?? "");
    const d = when ? new Date(when) : null;
    if (title && /^https?:\/\//.test(url)) out.push({ title: title.slice(0, 300), url: url.slice(0, 500), summary, published: d && !isNaN(d.getTime()) ? d : null });
  }
  return out;
}

export type KnownVenue = { name: string; kind: string };

const titleCased = (s: string) => {
  const w = s.split(/\s+/).filter((x) => /^[A-Za-z]/.test(x) && x.length > 3);
  return w.length >= 3 && w.filter((x) => /^[A-Z]/.test(x)).length / w.length > 0.6;
};
const escapeRe = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

/**
 * Which known venues an article names, without AI. A name of two or more real words ("Burnt Ends", "The Coconut
 * Club") counts wherever it appears, in any case. A one-word name counts written with its capital. If it's also an
 * everyday English word ("Native", "Cure") it only counts mid-sentence in a sentence-case line, never in a Title
 * Case Headline or as a sentence's first word; an unusual one ("Odette", "Atlas") counts anywhere.
 */
export function venuesIn(item: { title: string; summary: string }, known: KnownVenue[]): KnownVenue[] {
  const fields = [item.title, item.summary].filter(Boolean);
  const flat = ` ${fields.map(normName).join(" | ")} `;
  const found = new Map<string, KnownVenue>();
  for (const v of known) {
    const n = normName(v.name);
    if (!n || found.has(n)) continue;
    const bare = n.replace(/^the /, "");
    const words = bare.split(" ").filter((w) => w && !GENERIC.has(w));
    if (words.length >= 2) {
      if (flat.includes(` ${n} `) || flat.includes(` ${bare} `)) found.set(n, v);
      continue;
    }
    // One real word ("Odette", "Populus Cafe", "Homeground Coffee Roasters"): look for that word as written.
    const word = words.length === 1 ? v.name.split(/[^\p{L}\p{N}']+/u).find((t) => normName(t) === words[0]) ?? "" : "";
    if (word.length < 4 || !/^[A-Z]/.test(word)) continue;
    const at = `(^|[^A-Za-z0-9])${escapeRe(word)}(?![A-Za-z0-9])`;
    const re = new RegExp(at, "g"), once = new RegExp(at);
    const common = COMMON_WORDS.has(word.toLowerCase());
    const hit = fields.some((f) => {
      if (!common) return once.test(f);
      if (titleCased(f)) return false;
      for (const m of f.matchAll(re)) {
        const before = f.slice(0, (m.index ?? 0) + m[1].length).trimEnd();
        if (before && !/[.!?:]$/.test(before)) return true;
      }
      return false;
    });
    if (hit) found.set(n, v);
  }
  return [...found.values()];
}

/** Only articles that could name a venue: skip recipes, deals round-ups that aren't about places, and old posts. */
export function worthReading(item: FeedItem, now = new Date(), maxAgeDays = 60): boolean {
  if (item.published && now.getTime() - item.published.getTime() > maxAgeDays * 86_400_000) return false;
  const t = item.title.toLowerCase();
  if (/\brecipe|how to make|giveaway|horoscope|lottery|weather\b/.test(t)) return false;
  return true;
}

export type Mention = {
  nameKey: string; name: string; area: string; kind: string; why: string; signature: string;
  aesthetic: boolean; source: string; url: string; title: string; publishedAt: Date;
};

export type BuzzPlace = {
  nameKey: string; name: string; area: string; kind: string; why: string; signature: string; aesthetic: boolean;
  articles: number; sources: number; latest: Date; score: number;
  top: { source: string; title: string; url: string; publishedAt: Date };
};

/** Groups mentions by venue. Newer write-ups and more different sources count for more (half-life 45 days). */
export function rollUp(mentions: Mention[], now = new Date()): BuzzPlace[] {
  const by = new Map<string, Mention[]>();
  for (const m of mentions) by.set(m.nameKey, [...(by.get(m.nameKey) ?? []), m]);
  const out: BuzzPlace[] = [];
  for (const [nameKey, ms] of by) {
    ms.sort((a, b) => b.publishedAt.getTime() - a.publishedAt.getTime());
    const urls = new Set(ms.map((m) => m.url));
    const sources = new Set(ms.map((m) => m.source));
    const fresh = [...urls].reduce((a, u) => {
      const m = ms.find((x) => x.url === u)!;
      const age = Math.max(0, (now.getTime() - m.publishedAt.getTime()) / 86_400_000);
      return a + Math.pow(0.5, age / 45);
    }, 0);
    const best = ms.find((m) => m.why) ?? ms[0];
    out.push({
      nameKey, name: best.name, area: ms.find((m) => m.area)?.area ?? "", kind: best.kind,
      why: best.why, signature: ms.find((m) => m.signature)?.signature ?? "", aesthetic: ms.some((m) => m.aesthetic),
      articles: urls.size, sources: sources.size, latest: ms[0].publishedAt,
      score: Math.round((fresh + 0.5 * (sources.size - 1)) * 100) / 100,
      top: { source: ms[0].source, title: ms[0].title, url: ms[0].url, publishedAt: ms[0].publishedAt },
    });
  }
  return out.sort((a, b) => b.score - a.score);
}

const GENERIC = new Set(["the", "cafe", "coffee", "bar", "restaurant", "kitchen", "and", "by", "at", "co", "sg"]);

/**
 * The buzz entry for a venue, by name. Exact (normalised) names match; so does one name starting with the
 * other when the shorter still has two real words ("Tiong Bahru Bakery" ~ "Tiong Bahru Bakery Galicier").
 */
export function matchBuzz<T extends { nameKey: string }>(name: string, buzz: T[]): T | undefined {
  const n = normName(name);
  if (!n) return undefined;
  const exact = buzz.find((b) => b.nameKey === n);
  if (exact) return exact;
  return buzz.find((b) => {
    const [short, long] = b.nameKey.length <= n.length ? [b.nameKey, n] : [n, b.nameKey];
    const words = short.split(" ").filter((w) => !GENERIC.has(w));
    return words.length >= 2 && (long === short || long.startsWith(short + " "));
  });
}

/** "Eatbook wrote it up this week" style attribution. */
export function buzzLine(b: Pick<BuzzPlace, "top" | "sources" | "signature">, now = new Date()): string {
  const days = (now.getTime() - b.top.publishedAt.getTime()) / 86_400_000;
  const when = days < 8 ? "this week" : days < 32 ? "this month" : "lately";
  const who = b.sources > 1 ? `${b.top.source} and ${b.sources - 1} more wrote it up ${when}` : `${b.top.source} wrote it up ${when}`;
  return b.signature ? `${who}. Get the ${b.signature.charAt(0).toLowerCase()}${b.signature.slice(1)}` : who;
}

/**
 * How good a Google rating really is once you account for how many people gave it: a 4.9 from 12 people is
 * weaker than a 4.6 from 3,000. Pulls small counts towards a typical 4.2.
 */
export function trustedRating(rating: number, count: number, prior = 4.2, weight = 150): number {
  if (!rating || count <= 0) return prior;
  return (count / (count + weight)) * rating + (weight / (count + weight)) * prior;
}

/** Whether Google's own facts say the place serves what we're about to suggest it for. Unknown is fine. */
export function servesWhat(kind: string, want: string, g: {
  servesCoffee?: boolean; servesBreakfast?: boolean; servesBrunch?: boolean; servesLunch?: boolean; servesDinner?: boolean;
  servesBeer?: boolean; servesWine?: boolean; servesCocktails?: boolean;
}): boolean {
  const w = want || kind;
  if (w === "coffee") return g.servesCoffee !== false;
  if (w === "bar") return !(g.servesBeer === false && g.servesWine === false && g.servesCocktails === false);
  if (w === "breakfast") return !(g.servesBreakfast === false && g.servesBrunch === false);
  if (w === "brunch") return !(g.servesBrunch === false && g.servesBreakfast === false);
  if (w === "lunch") return g.servesLunch !== false;
  if (w === "dinner") return g.servesDinner !== false;
  return true;
}

/** Splits the grounded answer into its labelled lines; anything unlabelled is kept as the whole text. */
export function wordLines(text: string): { found: boolean; love: string; order: string; headsUp: string; vibe: string } {
  const pick = (label: string) => text.match(new RegExp(`^\\s*[*-]?\\s*\\**${label}\\**\\s*:\\s*(.+)$`, "im"))?.[1].replace(/\*+/g, "").trim() ?? "";
  const found = !/\bNOT FOUND\b/.test(text);
  return { found, love: pick("Loved for"), order: pick("Order"), headsUp: pick("Heads-up"), vibe: pick("Vibe") };
}


/** Whether a kind of place suits the hour (the phone's local time): cafés 6 am to 6 pm, bars 5 pm to 3 am. */
export function suitsHour(kind: string, hour: number): boolean {
  if (kind === "coffee") return hour >= 6 && hour < 18;
  if (kind === "bar") return hour >= 17 || hour < 3;
  return true;
}
