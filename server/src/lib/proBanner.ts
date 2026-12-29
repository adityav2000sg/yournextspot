/**
 * The Pro card on Home, set in Railway without an app update: PRO_BANNER=0 hides it, and PRO_BANNER_LINES replaces its
 * words, as JSON by language: {"en": [["Title", "Line"], ...], "es": [...]}. The app shows its own words for a
 * language that isn't here, so a slip while typing can only ever mean "the usual words", never a broken /me.
 */
export const BANNER_LANGS = ["en", "es", "pt-BR", "pt-PT", "pl"] as const;
export type BannerLines = Partial<Record<(typeof BANNER_LANGS)[number], [string, string][]>>;
export type ProBanner = { on: boolean; lines?: BannerLines };

const TITLE = 40, LINE = 80, MOST = 10;
/** Whole characters, so an accent or a flag is never cut in half. */
const cut = (v: unknown, max: number) => (typeof v === "string" ? [...new Intl.Segmenter().segment(v.replace(/\s+/g, " ").trim())].slice(0, max).map((s) => s.segment).join("").trim() : "");

export function proBannerFrom(on: string | undefined, lines: string | undefined): ProBanner {
  const banner: ProBanner = { on: (on ?? "").trim() !== "0" };
  let raw: unknown = null;
  try { raw = lines?.trim() ? JSON.parse(lines) : null; } catch { console.warn("PRO_BANNER_LINES isn't valid JSON, so the app keeps its own words."); }
  if (!raw || typeof raw !== "object") return banner;
  const good: BannerLines = {};
  for (const lang of BANNER_LANGS) {
    const list = (raw as Record<string, unknown>)[lang];
    if (!Array.isArray(list)) continue;
    const pairs = list.filter(Array.isArray).map((p): [string, string] => [cut(p[0], TITLE), cut(p[1], LINE)]).filter(([title, line]) => title && line);
    if (pairs.length) good[lang] = pairs.slice(0, MOST);
  }
  return Object.keys(good).length ? { ...banner, lines: good } : banner;
}
