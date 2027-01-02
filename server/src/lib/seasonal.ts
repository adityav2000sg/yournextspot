import { prisma } from "../prisma.js";
import { parseStarred } from "./dishes.js";
import { hasPush, pushToUser, type Alert } from "./push.js";
import { asLang, firstOf, type Lang } from "./pushText.js";

/**
 * Chili's once-a-year moments, sent hourly to whoever's local clock has reached them:
 * - N4 "hottakes-ready", 20 Dec at 7pm: Hot Takes are ready (people with at least 3 visits this year).
 * - N4 "hottakes-last", 28 Dec at 7pm: a last call for anyone who hasn't shared theirs (the card goes on 31 Dec).
 * - N16 "newyear", 1 Jan at 10am: last year's favourite place, for people who rated at least five and loved one. Nobody
 *   else gets anything: there's nothing true to tell them (docs/brand/VOICE.md).
 * Each person gets each moment once (an AiUsage marker, like the Sunday digest). Pure helpers are exported for tests.
 */
export type MomentId = "hottakes-ready" | "hottakes-last" | "newyear";
export const MOMENTS: { id: MomentId; month: number; day: number; hour: number }[] = [
  { id: "hottakes-ready", month: 12, day: 20, hour: 19 },
  { id: "hottakes-last", month: 12, day: 28, hour: 19 },
  { id: "newyear", month: 1, day: 1, hour: 10 },
];
export const MIN_VISITS_FOR_HOT_TAKES = 3;
export const MIN_PLACES_FOR_NEW_YEAR = 5;

/** Local year, month, day and hour in that zone (Singapore when unknown). */
export function localParts(timeZone: string | null | undefined, at = new Date()): { year: number; month: number; day: number; hour: number } {
  const fmt = (tz: string) => new Intl.DateTimeFormat("en-GB", { timeZone: tz, year: "numeric", month: "numeric", day: "numeric", hour: "numeric", hourCycle: "h23" }).formatToParts(at);
  let parts;
  try { parts = fmt(timeZone || "Asia/Singapore"); } catch { parts = fmt("Asia/Singapore"); }
  const n = (t: string) => Number(parts.find((p) => p.type === t)?.value);
  return { year: n("year"), month: n("month"), day: n("day"), hour: n("hour") };
}

/** The moment due for this zone right now, if any. A moment is due from its hour until 23:59 that day, so a missed hour still sends. */
export function momentDue(timeZone: string | null | undefined, at = new Date()) {
  const p = localParts(timeZone, at);
  const m = MOMENTS.find((x) => x.month === p.month && x.day === p.day && p.hour >= x.hour && p.hour < 22);
  return m ? { ...m, year: p.year } : null;
}

type Loved = { place: string; key: string; verdict: number | null; rank: number | null; at: Date; who: string[]; dish: string | null };

/** The year's favourite: the best verdict, then its place in their own ranking, then the newest. By the last visit to each. */
export function favourite(visits: Loved[]): Loved | null {
  const last = new Map<string, Loved>();
  for (const v of visits) if (v.verdict != null && (last.get(v.key)?.at ?? 0) < v.at) last.set(v.key, v);
  if (last.size < MIN_PLACES_FOR_NEW_YEAR) return null;
  return [...last.values()].filter((v) => (v.verdict ?? 0) >= 4)
    .sort((a, b) => (b.verdict ?? 0) - (a.verdict ?? 0) || (a.rank ?? 1e9) - (b.rank ?? 1e9) || b.at.getTime() - a.at.getTime())[0] ?? null;
}

export function newYearAlert(l: Lang, year: number, best: Loved, timeZone?: string | null): Alert {
  const tag = { en: "en-GB", es: "es", "pt-BR": "pt-BR", "pt-PT": "pt-PT", pl: "pl" }[l];
  let when: string;
  try { when = new Intl.DateTimeFormat(tag, { month: "long", timeZone: timeZone || "Asia/Singapore" }).format(best.at); } catch { when = new Intl.DateTimeFormat(tag, { month: "long", timeZone: "UTC" }).format(best.at); }
  // One person is named. More than one, or nobody: no name.
  const who = best.who.length === 1 ? firstOf(best.who[0], l) : null, dish = best.dish, y = year - 1, p = best.place;
  const t: Record<Lang, Alert> = {
    en: { title: `Your favourite of ${y} was ${p}`, body: `You went in ${when}${who ? ` with ${who}` : ""}${dish ? ` and your favourite was the ${dish}` : ""}. Happy New Year.` },
    es: { title: `Tu favorito de ${y}: ${p}`, body: `Fuiste en ${when}${who ? ` con ${who}` : ""}.${dish ? ` Lo que destacaste: ${dish}.` : ""} Feliz año nuevo.` },
    "pt-BR": { title: `Seu favorito de ${y}: ${p}`, body: `Você foi em ${when}${who ? ` com ${who}` : ""}.${dish ? ` Seu destaque: ${dish}.` : ""} Feliz ano novo.` },
    "pt-PT": { title: `O teu favorito de ${y}: ${p}`, body: `Foste em ${when}${who ? ` com ${who}` : ""}.${dish ? ` O teu destaque: ${dish}.` : ""} Feliz ano novo.` },
    pl: { title: `Twoje ulubione miejsce ${y}: ${p}`, body: `Ostatnia wizyta: ${when}${who ? `, razem z: ${who}` : ""}.${dish ? ` Twój hit: ${dish}.` : ""} Szczęśliwego Nowego Roku.` },
  };
  return t[l];
}

export function momentAlert(id: Exclude<MomentId, "newyear">, year: number, l: Lang = "en"): Alert {
  const ready: Record<Lang, Alert> = {
    en: { title: `Your ${year} Hot Takes are ready`, body: "See your year in restaurants, cafés and bars. You can open it until 31 December." },
    es: { title: `Tus Hot Takes de ${year} están listos`, body: "Mira tu año en restaurantes, cafeterías y bares. Puedes abrirlo hasta el 31 de diciembre." },
    "pt-BR": { title: `Seu Hot Takes de ${year} está pronto`, body: "Veja seu ano em restaurantes, cafés e bares. Dá para abrir até 31 de dezembro." },
    "pt-PT": { title: `O teu Hot Takes de ${year} está pronto`, body: "Vê o teu ano em restaurantes, cafés e bares. Podes abri-lo até 31 de dezembro." },
    pl: { title: `Twoje Hot Takes ${year} są gotowe`, body: "Zobacz swój rok w restauracjach, kawiarniach i barach. Dostępne do 31 grudnia." },
  };
  const last: Record<Lang, Alert> = {
    en: { title: `Your ${year} Hot Takes are up until 31 December`, body: "You can still open them and share the card." },
    es: { title: `Tus Hot Takes de ${year}, hasta el 31 de diciembre`, body: "Aún puedes abrirlos y compartir la tarjeta." },
    "pt-BR": { title: `Seu Hot Takes de ${year} fica até 31 de dezembro`, body: "Ainda dá para abrir e compartilhar o cartão." },
    "pt-PT": { title: `O teu Hot Takes de ${year} fica até 31 de dezembro`, body: "Ainda o podes abrir e partilhar o cartão." },
    pl: { title: `Twoje Hot Takes ${year} są dostępne do 31 grudnia`, body: "Możesz je jeszcze otworzyć i udostępnić kartę." },
  };
  return (id === "hottakes-ready" ? ready : last)[l];
}

export async function runMoments(now = new Date()): Promise<number> {
  if (!hasPush) return 0;
  const people = await prisma.user.findMany({
    where: { pushTokens: { some: {} } },
    select: { id: true, timeZone: true, pushTokens: { select: { locale: true }, orderBy: { updatedAt: "desc" }, take: 1 } },
  });
  let sent = 0;
  for (const p of people) {
    const m = momentDue(p.timeZone, now);
    if (!m) continue;
    const day = `${m.year}-${String(m.month).padStart(2, "0")}-${String(m.day).padStart(2, "0")}`;
    const kind = `moment:${m.id}:${p.id}`;
    if (await prisma.aiUsage.findUnique({ where: { day_kind: { day, kind } } })) continue;

    let alert: Alert;
    let data: Record<string, string> | undefined;
    if (m.id === "newyear") {
      const rows = await prisma.visitEntry.findMany({
        where: { userId: p.id, verdict: { not: null }, justMe: false, visitDate: { gte: new Date(Date.UTC(m.year - 1, 0, 1)), lt: new Date(Date.UTC(m.year, 0, 1)) } },
        select: { applePlaceId: true, googlePlaceId: true, customName: true, city: true, verdict: true, rank: true, visitDate: true, withNames: true, answers: true },
      });
      const best = favourite(rows.filter((v) => v.customName).map((v) => ({
        place: v.customName!, key: v.applePlaceId ?? v.googlePlaceId ?? `${v.customName}|${v.city ?? ""}`.toLowerCase(), verdict: v.verdict, rank: v.rank,
        at: v.visitDate, who: v.withNames, dish: parseStarred((v.answers as Record<string, unknown> | null)?.dishes),
      })));
      if (!best) continue;
      alert = newYearAlert(asLang(p.pushTokens[0]?.locale), m.year, best, p.timeZone);
    } else {
      const since = new Date(Date.UTC(m.year, 0, 1) - 14 * 3_600_000);
      const visits = await prisma.visitEntry.count({ where: { userId: p.id, visitDate: { gte: since } } });
      if (visits < MIN_VISITS_FOR_HOT_TAKES) continue;
      if (m.id === "hottakes-last" && (await prisma.hotTakesShare.findUnique({ where: { userId_year: { userId: p.id, year: m.year } } }))) continue;
      alert = momentAlert(m.id, m.year, asLang(p.pushTokens[0]?.locale));
    }
    await prisma.aiUsage.upsert({ where: { day_kind: { day, kind } }, create: { day, kind, count: 1 }, update: { count: { increment: 1 } } });
    const kindTag = m.id === "newyear" ? "newyear" : "hottakes";
    if (await pushToUser(p.id, alert, { thread: kindTag, kind: kindTag, collapseId: `${m.id}-${m.year}`, data, anyPhone: true })) sent++;
  }
  return sent;
}

export function startMoments() {
  const run = () => runMoments().then((n) => { if (n) console.log(`Moments: sent ${n}.`); }).catch((e) => console.warn("Moments failed:", (e as Error).message));
  const first = 3_600_000 - (Date.now() % 3_600_000) + 240_000;
  setTimeout(() => { void run(); setInterval(run, 3_600_000).unref(); }, first).unref();
}
