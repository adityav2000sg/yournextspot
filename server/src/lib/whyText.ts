import type { Lang } from "./pushText.js";
import { voteIn } from "./voteText.js";

/**
 * Why a place is suggested, in the phone's language: the lines /recs/rank writes itself, on top of the ones
 * lib/voteText.ts knows. English stays as it was. Only these exact sentences are translated, so a reason an AI wrote is
 * never touched. Nothing here says whether anybody is a he or a she.
 */
type Not = Exclude<Lang, "en">;
type Say = Record<Not, string>;

const WHOLE: Record<string, Say> = {
  "An old favourite. Worth a return trip": { es: "Un favorito de siempre. Merece otra visita", "pt-BR": "Um favorito de sempre. Vale voltar", "pt-PT": "Um favorito de sempre. Vale a pena voltar", pl: "Sprawdzone ulubione miejsce. Warto wrócić" },
  "People with your taste loved it": { es: "Le encantó a gente con tu mismo gusto", "pt-BR": "Pessoas com o seu gosto amaram", "pt-PT": "Pessoas com o teu gosto adoraram", pl: "Zachwyca osoby o podobnym guście" },
  "Food creators are posting about it on Instagram": { es: "En Instagram se habla de este sitio", "pt-BR": "Estão falando deste lugar no Instagram", "pt-PT": "Fala-se deste sítio no Instagram", pl: "O tym miejscu mówi się na Instagramie" },
  "Easily one of the best-looking spots around": { es: "De los sitios más bonitos de la zona", "pt-BR": "Um dos lugares mais bonitos da região", "pt-PT": "Um dos sítios mais bonitos da zona", pl: "Jedno z najładniejszych miejsc w okolicy" },
  "Well regarded, and new to you": { es: "Con buena fama, y nuevo para ti", "pt-BR": "Bem falado, e novo para você", "pt-PT": "Bem falado, e novo para ti", pl: "Cenione miejsce, a dla ciebie nowe" },
};

const WHEN: Record<string, Say> = {
  "this week": { es: "esta semana", "pt-BR": "esta semana", "pt-PT": "esta semana", pl: "w tym tygodniu" },
  "this month": { es: "este mes", "pt-BR": "este mês", "pt-PT": "este mês", pl: "w tym miesiącu" },
  lately: { es: "hace poco", "pt-BR": "há pouco tempo", "pt-PT": "há pouco tempo", pl: "ostatnio" },
};

/** lib/buzz.ts buzzLine: who wrote about it and when, then what to order. */
const PRESS = /^(.+?)(?: and (\d+) more)? wrote it up (this week|this month|lately)(?:\. Get the (.+))?$/s;
function press([, who, more, when, dish]: string[], l: Not): string {
  const w = WHEN[when][l], n = Number(more ?? 0);
  const said = {
    es: `Reseña en ${who}${n ? ` y en ${n} más` : ""}, ${w}`,
    "pt-BR": `Saiu em ${who}${n ? ` e em mais ${n}` : ""}, ${w}`,
    "pt-PT": `Saiu em ${who}${n ? ` e em mais ${n}` : ""}, ${w}`,
    pl: `Piszą o tym miejscu: ${who}${n ? ` (+${n})` : ""}, ${w}`,
  }[l];
  return dish ? `${said}. ${{ es: "Hay que pedir", "pt-BR": "Vale pedir", "pt-PT": "Vale a pena pedir", pl: "Warto zamówić" }[l]}: ${dish}` : said;
}

/** One of our own reasons in this language, or the line as it is (English, or not one of ours). */
export function reasonIn(line: string, l: Lang): string {
  if (l === "en") return line;
  if (Object.hasOwn(WHOLE, line)) return WHOLE[line][l];
  const buzz = line.match(PRESS);
  if (buzz) return press(buzz, l);
  // What the two have in common is a list of our English tags, so the other languages leave it at the place.
  const twin = line.match(/^Because you loved (.+?)(?:: same .+ feel)?$/s);
  if (twin) return { es: `Porque te encantó ${twin[1]}`, "pt-BR": `Porque você amou ${twin[1]}`, "pt-PT": `Porque adoraste ${twin[1]}`, pl: `Bo lubisz to miejsce: ${twin[1]}` }[l];
  return /^\d\.\d on Google from [\d,]+ people$/.test(line) ? voteIn(line, l) : line;
}

/** The line of a vote. Every one is ours, so the wider rules in voteText.ts are safe here. */
export function vouchIn(line: string, l: Lang): string {
  if (l === "en") return line;
  const own = reasonIn(line, l);
  if (own !== line) return own;
  // "A friend": someone with no name on their account.
  const [, who, rest] = line.match(/^(A friend|\S+)( loved it| and \d+ more friends? loved it)$/) ?? [];
  if (!who) return voteIn(line, l);
  const name = who === "A friend" ? { es: "alguien", "pt-BR": "alguém", "pt-PT": "alguém", pl: "ktoś" }[l] : who;
  const s = rest !== " loved it" ? voteIn(name + rest, l) : { es: `A ${name} le encantó`, "pt-BR": `${name} amou`, "pt-PT": `${name} adorou`, pl: `${name} poleca to miejsce` }[l];
  return who === "A friend" ? s.charAt(0).toUpperCase() + s.slice(1) : s;
}

/** The picks /recs/rank answers with. With a vote behind a pick, its reason is that vote's line. `byAI`: keys whose reason an AI wrote, left alone. */
export function picksIn<P extends { key: string; reason: string; vouch?: { line: string } }>(picks: P[], l: Lang, byAI: ReadonlySet<string> = new Set()): P[] {
  if (l === "en") return picks;
  return picks.map((p) => ({
    ...p,
    reason: byAI.has(p.key) ? p.reason : p.vouch && p.reason === p.vouch.line ? vouchIn(p.reason, l) : reasonIn(p.reason, l),
    ...(p.vouch ? { vouch: { ...p.vouch, line: vouchIn(p.vouch.line, l) } } : {}),
  }));
}
