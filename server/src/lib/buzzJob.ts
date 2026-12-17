import { env } from "../env.js";
import { prisma } from "../prisma.js";
import { DEFAULT_FEEDS, feedsFor, parseFeed, rollUp, venuesIn, worthReading, type BuzzPlace, type Feed, type KnownVenue } from "./buzz.js";
import { guideFor } from "./guide.js";
import { geminiJson, spend } from "./gemini.js";
import { normName } from "./placeMatch.js";

/** The feed list: BUZZ_FEEDS_JSON when it's set and valid, otherwise the built-in one. */
export function allFeeds(): Record<string, Feed[]> {
  if (env.buzzFeedsJson) {
    try {
      const j = JSON.parse(env.buzzFeedsJson) as Record<string, Feed[]>;
      if (j && typeof j === "object") return j;
    } catch { /* fall back */ }
  }
  return DEFAULT_FEEDS;
}

const REFRESH_DAYS = 7;
const KINDS = ["restaurant", "coffee", "bar"];

async function fetchFeed(url: string): Promise<string | null> {
  try {
    const r = await fetch(url, {
      headers: { "User-Agent": "ChiliBot/1.0 (venue mentions with links back to the article)", Accept: "application/rss+xml, application/atom+xml, application/xml, text/xml" },
      signal: AbortSignal.timeout(12_000),
      redirect: "follow",
    });
    if (!r.ok) return null;
    const text = await r.text();
    return text.length > 5_000_000 ? text.slice(0, 5_000_000) : text;
  } catch {
    return null;
  }
}

type Extracted = { article: number; venues: { name: string; area: string; kind: string; why: string; signature: string; aesthetic: boolean }[] };

/** Which venues in this city a batch of article titles and summaries name. One Gemini call per batch. */
async function extract(city: string, items: { title: string; summary: string }[]): Promise<Extracted[]> {
  if (!(await spend("buzz-read", env.buzzAiDailyCap))) return [];
  const list = items.map((it, i) => `${i + 1}. ${it.title}\n   ${it.summary.slice(0, 400)}`).join("\n");
  const prompt = `These are recent food and drink articles (title and summary) from local publications. For each article,
list the specific restaurants, cafés, bakeries, dessert spots and bars in ${city} that it names or is about.
Only real, named venues in ${city}; skip chains' generic mentions, supermarkets, hotels unless it's their restaurant or bar,
food products, events and people. If an article names none, return it with no venues.
For each venue:
- name: the venue's name only, as people would search it
- area: neighbourhood if the text says it, else ""
- kind: restaurant, coffee (cafés, bakeries, dessert) or bar
- why: max 12 words, in your own words, why it's being written about (new opening, viral dish, best-of list...)
- signature: the dish or drink the text singles out, else ""
- aesthetic: true only if the text stresses the look, design, view or that it's very Instagrammable
Articles:
${list}`;
  const schema = {
    type: "ARRAY",
    items: {
      type: "OBJECT",
      properties: {
        article: { type: "INTEGER" },
        venues: {
          type: "ARRAY",
          items: {
            type: "OBJECT",
            properties: {
              name: { type: "STRING" }, area: { type: "STRING" }, kind: { type: "STRING", enum: KINDS },
              why: { type: "STRING" }, signature: { type: "STRING" }, aesthetic: { type: "BOOLEAN" },
            },
            required: ["name", "area", "kind", "why", "signature", "aesthetic"],
          },
        },
      },
      required: ["article", "venues"],
    },
  };
  return (await geminiJson<Extracted[]>(prompt, schema, { maxTokens: 8000, timeoutMs: 40_000, label: "buzz-read" })) ?? [];
}

/**
 * The venues we already know in a city, for reading the press without AI: every guide and Chili's pick there, and
 * the places people have logged there (names only, nothing about who).
 */
async function knownVenues(city: string): Promise<KnownVenue[]> {
  const out: KnownVenue[] = guideFor(city).flatMap((g) => g.name.split("/").map((n) => ({ name: n.trim(), kind: g.kind })));
  const logged = await prisma.visitEntry.findMany({
    where: { city: { equals: city, mode: "insensitive" }, justMe: false },
    select: { customName: true, customCategory: true, spot: { select: { name: true, category: true } } },
    take: 20_000,
  });
  for (const v of logged) {
    const name = v.customName ?? v.spot?.name;
    if (name) out.push({ name, kind: v.customCategory ?? v.spot?.category ?? "restaurant" });
  }
  const seen = new Set<string>();
  return out.filter((v) => { const k = normName(v.name); return k.length >= 3 && !seen.has(k) && seen.add(k); });
}

/** Reads one city's feeds: new articles only, at most 45 per run (AI) or every new one (no AI). */
export async function refreshCity(city: string, feeds: Feed[]): Promise<void> {
  let ok = 0, articles = 0, mentions = 0;
  const failed: string[] = [];
  const fresh: { feed: Feed; title: string; url: string; summary: string; published: Date | null }[] = [];
  for (const feed of feeds) {
    const xml = await fetchFeed(feed.url);
    const items = xml ? parseFeed(xml) : [];
    if (!items.length) { failed.push(feed.name); continue; }
    ok++;
    // Read means read for this city: another city sharing the feed looks for its own venues in the same articles.
    const urls = items.map((i) => i.url);
    const seen = new Set([
      ...(await prisma.buzzRead.findMany({ where: { city, url: { in: urls } }, select: { url: true } })).map((a) => a.url),
      // Articles read before per-city tracking: BuzzArticle.city is the city that read them.
      ...(await prisma.buzzArticle.findMany({ where: { city, url: { in: urls } }, select: { url: true } })).map((a) => a.url),
    ]);
    // Without AI, reading is free, so every recent article is checked again each run (new names we've learned since
    // can match); mentions are upserted, so nothing doubles up.
    for (const it of items) if ((!env.geminiApiKey || !seen.has(it.url)) && !fresh.some((f) => f.url === it.url) && worthReading(it)) fresh.push({ feed, ...it });
  }
  fresh.sort((a, b) => (b.published?.getTime() ?? 0) - (a.published?.getTime() ?? 0));
  // No AI (the default): look for the venues we already know in each article's title and summary.
  const known = env.geminiApiKey ? [] : await knownVenues(city);
  const take = fresh.slice(0, env.geminiApiKey ? 45 : 400);
  for (let i = 0; i < take.length; i += 15) {
    const batch = take.slice(i, i + 15);
    const got: Extracted[] = env.geminiApiKey
      ? await extract(city, batch)
      : batch.map((it, j) => ({
          article: j + 1,
          venues: venuesIn(it, known).map((v) => ({ name: v.name, area: "", kind: v.kind, why: "", signature: "", aesthetic: false })),
        }));
    if (!got.length) break;   // out of allowance or Gemini down: try these again next run
    for (const a of got) {
      const it = batch[a.article - 1];
      if (!it) continue;
      for (const v of a.venues ?? []) {
        const nameKey = normName(v.name ?? "");
        if (!nameKey || nameKey.length < 2) continue;
        await prisma.buzzMention.upsert({
          where: { url_nameKey: { url: it.url, nameKey } },
          create: {
            city, nameKey, name: v.name.slice(0, 120), area: (v.area ?? "").slice(0, 80), kind: KINDS.includes(v.kind) ? v.kind : "restaurant",
            why: (v.why ?? "").slice(0, 120), signature: (v.signature ?? "").slice(0, 80), aesthetic: !!v.aesthetic,
            source: it.feed.name, url: it.url, title: it.title.slice(0, 300), publishedAt: it.published ?? new Date(),
          },
          update: {},
        });
        mentions++;
      }
    }
    for (const it of batch) {
      await prisma.buzzArticle.upsert({
        where: { url: it.url },
        create: { url: it.url, city, source: it.feed.name, title: it.title.slice(0, 300), publishedAt: it.published },
        update: {},
      });
      articles++;
    }
    await prisma.buzzRead.createMany({ data: batch.map((it) => ({ city, url: it.url })), skipDuplicates: true });
  }
  if (ok === 0) {
    // Every feed failed (network, a site down): don't count it as read, so the next 6-hourly tick tries again
    // instead of waiting a week. Still record which feeds failed if the city has a row.
    await prisma.buzzCity.updateMany({ where: { city }, data: { feedsOk: 0, feedsFailed: failed } });
    return;
  }
  await prisma.buzzCity.upsert({
    where: { city },
    create: { city, refreshedAt: new Date(), feedsOk: ok, feedsFailed: failed, articles, mentions },
    update: { refreshedAt: new Date(), feedsOk: ok, feedsFailed: failed, articles, mentions },
  });
}

let running = false;

/**
 * A city is due when it has never been read, its last read is a week old (a day without AI), or its last read found nothing (every
 * Gemini call failed, or nothing new was out) and is 6 hours old. Without that last rule one bad run waits a
 * week: on 7 Dec every city ran while the Gemini model was 404ing, so nothing was read until the 14th.
 */
export function isDue(row: { refreshedAt: Date; articles: number; mentions?: number } | undefined, now = Date.now(), boot = false, ai = true): boolean {
  if (!row) return true;
  // The first tick after a deploy tries any city whose last read found nothing, so a fix shows up right away.
  if (boot && (row.articles === 0 || row.mentions === 0)) return true;
  const age = now - row.refreshedAt.getTime();
  // Without AI a read costs nothing, so the press is read daily instead of weekly.
  return age >= (ai ? REFRESH_DAYS : 1) * 86_400_000 || (row.articles === 0 && age >= 6 * 3_600_000);
}

/** Every 6 hours, refresh any city that's due (see isDue). */
export function startBuzzRefresh(): void {
  let boot = true;
  const tick = async () => {
    if (running) return;
    const first = boot;
    boot = false;
    running = true;
    try {
      const feeds = allFeeds();
      const done = new Map((await prisma.buzzCity.findMany()).map((c) => [c.city, c]));
      for (const city of Object.keys(feeds)) {
        if (!isDue(done.get(city), Date.now(), first, Boolean(env.geminiApiKey))) continue;
        await refreshCity(city, feeds[city]);
      }
    } catch (e) {
      console.error("Talked-about refresh failed:", e);
    } finally {
      running = false;
    }
  };
  setTimeout(tick, 90_000);
  setInterval(tick, 6 * 3_600_000);
}

const cache = new Map<string, { at: number; places: BuzzPlace[] }>();

/** What a city's press has been writing about over the last four months, best first (cached for 10 minutes). */
export async function buzzFor(city: string): Promise<BuzzPlace[]> {
  const f = feedsFor(city, allFeeds());
  if (!f) return [];
  const hit = cache.get(f.city);
  if (hit && Date.now() - hit.at < 600_000) return hit.places;
  const since = new Date(Date.now() - 120 * 86_400_000);
  const rows = await prisma.buzzMention.findMany({ where: { city: f.city, publishedAt: { gte: since } }, orderBy: { publishedAt: "desc" }, take: 2000 });
  const places = rollUp(rows);
  cache.set(f.city, { at: Date.now(), places });
  return places;
}
