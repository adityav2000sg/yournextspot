import type { Lang } from "./pushText.js";

/**
 * The line behind a pick ("Loved by 12 people on Chili", "Two MICHELIN stars, Italy 2027") in the phone's language.
 * The English line is written once, where the vote is counted, and is put into the other languages here. A line this
 * file doesn't know stays English, and tests/voteText.test.mts fails when a guide list brings a new kind of line.
 * Lists keep their own names. Words for a friend never say whether they're a he or a she.
 */
type Not = Exclude<Lang, "en">;
type Say = Record<Not, string>;

const PLACES: Record<string, Say> = {
  "Great Britain & Ireland": { es: "Gran Bretaña e Irlanda", "pt-BR": "Grã-Bretanha e Irlanda", "pt-PT": "Grã-Bretanha e Irlanda", pl: "Wielka Brytania i Irlandia" },
  "GB & Ireland": { es: "Gran Bretaña e Irlanda", "pt-BR": "Grã-Bretanha e Irlanda", "pt-PT": "Grã-Bretanha e Irlanda", pl: "Wielka Brytania i Irlandia" },
  Portugal: { es: "Portugal", "pt-BR": "Portugal", "pt-PT": "Portugal", pl: "Portugalia" },
  Poland: { es: "Polonia", "pt-BR": "Polônia", "pt-PT": "Polónia", pl: "Polska" },
  Spain: { es: "España", "pt-BR": "Espanha", "pt-PT": "Espanha", pl: "Hiszpania" },
  France: { es: "Francia", "pt-BR": "França", "pt-PT": "França", pl: "Francja" },
  Italy: { es: "Italia", "pt-BR": "Itália", "pt-PT": "Itália", pl: "Włochy" },
  Germany: { es: "Alemania", "pt-BR": "Alemanha", "pt-PT": "Alemanha", pl: "Niemcy" },
  "Thailand": { es: "Tailandia", "pt-BR": "Tailândia", "pt-PT": "Tailândia", pl: "Tajlandia" },
  "Hong Kong & Macau": { es: "Hong Kong y Macao", "pt-BR": "Hong Kong e Macau", "pt-PT": "Hong Kong e Macau", pl: "Hongkong i Makau" },
  "Malaysia": { es: "Malasia", "pt-BR": "Malásia", "pt-PT": "Malásia", pl: "Malezja" },
  "Kyoto & Osaka": { es: "Kioto y Osaka", "pt-BR": "Quioto e Osaka", "pt-PT": "Quioto e Osaka", pl: "Kioto i Osaka" },
  "Tokyo": { es: "Tokio", "pt-BR": "Tóquio", "pt-PT": "Tóquio", pl: "Tokio" },
  "Taiwan": { es: "Taiwán", "pt-BR": "Taiwan", "pt-PT": "Taiwan", pl: "Tajwan" },
  "Vietnam": { es: "Vietnam", "pt-BR": "Vietnã", "pt-PT": "Vietname", pl: "Wietnam" },
  "Türkiye": { es: "Turquía", "pt-BR": "Turquia", "pt-PT": "Turquia", pl: "Turcja" },
  "Greece": { es: "Grecia", "pt-BR": "Grécia", "pt-PT": "Grécia", pl: "Grecja" },
  "Austria": { es: "Austria", "pt-BR": "Áustria", "pt-PT": "Áustria", pl: "Austria" },
  "Czechia": { es: "Chequia", "pt-BR": "Tchéquia", "pt-PT": "Chéquia", pl: "Czechy" },
  "Hungary": { es: "Hungría", "pt-BR": "Hungria", "pt-PT": "Hungria", pl: "Węgry" },
  "Netherlands": { es: "Países Bajos", "pt-BR": "Países Baixos", "pt-PT": "Países Baixos", pl: "Holandia" },
  "Dubai": { es: "Dubái", "pt-BR": "Dubai", "pt-PT": "Dubai", pl: "Dubaj" },
  "Abu Dhabi": { es: "Abu Dabi", "pt-BR": "Abu Dhabi", "pt-PT": "Abu Dhabi", pl: "Abu Zabi" },
  California: { es: "California", "pt-BR": "Califórnia", "pt-PT": "Califórnia", pl: "Kalifornia" },
  "New York": { es: "Nueva York", "pt-BR": "Nova York", "pt-PT": "Nova Iorque", pl: "Nowy Jork" },
  Philadelphia: { es: "Filadelfia", "pt-BR": "Filadélfia", "pt-PT": "Filadélfia", pl: "Filadelfia" },
};
/** "Italy 2027" with the country as this language says it. */
const where = (s: string, l: Not) => {
  const [, name, year] = s.match(/^(.*?)( \d{4})?$/)!;
  return (PLACES[name]?.[l] ?? name) + (year ?? "");
};

/** Whole lines that only one list uses. */
const WHOLE: Record<string, Say> = {
  "A Chili pick": { es: "Elegido por Chili", "pt-BR": "Escolha do Chili", "pt-PT": "Escolha do Chili", pl: "Wybór Chili" },
  "On Time Out's 50 best cafés in Singapore": { es: "Entre los 50 mejores cafés de Singapur según Time Out", "pt-BR": "Entre os 50 melhores cafés de Singapura segundo a Time Out", "pt-PT": "Entre os 50 melhores cafés de Singapura segundo a Time Out", pl: "Wśród 50 najlepszych kawiarni Singapuru według Time Out" },
  "On Tatler's best coffee in Singapore": { es: "Entre el mejor café de Singapur según Tatler", "pt-BR": "Entre os melhores cafés de Singapura segundo a Tatler", "pt-PT": "Entre os melhores cafés de Singapura segundo a Tatler", pl: "Wśród najlepszej kawy w Singapurze według Tatlera" },
  "On Time Out's best coffee roasters in Singapore": { es: "Entre los mejores tostadores de café de Singapur según Time Out", "pt-BR": "Entre as melhores torrefações de Singapura segundo a Time Out", "pt-PT": "Entre as melhores torrefações de Singapura segundo a Time Out", pl: "Wśród najlepszych palarni kawy w Singapurze według Time Out" },
  "Tre Gamberi, Gambero Rosso's top mark for a trattoria, 2027": { es: "Tre Gamberi, la nota más alta de Gambero Rosso para una trattoria, 2027", "pt-BR": "Tre Gamberi, a nota máxima do Gambero Rosso para uma trattoria, 2027", "pt-PT": "Tre Gamberi, a nota máxima do Gambero Rosso para uma trattoria, 2027", pl: "Tre Gamberi, najwyższa ocena Gambero Rosso dla trattorii, 2027" },
  "Three cups, Gambero Rosso's top mark for a café, 2027": { es: "Tres tazas, la nota más alta de Gambero Rosso para un café, 2027", "pt-BR": "Três xícaras, a nota máxima do Gambero Rosso para um café, 2027", "pt-PT": "Três chávenas, a nota máxima do Gambero Rosso para um café, 2027", pl: "Trzy filiżanki, najwyższa ocena Gambero Rosso dla kawiarni, 2027" },
};

const STARS: Record<string, Say> = {
  One: { es: "Una estrella MICHELIN", "pt-BR": "Uma estrela MICHELIN", "pt-PT": "Uma estrela MICHELIN", pl: "Jedna gwiazdka MICHELIN" },
  Two: { es: "Dos estrellas MICHELIN", "pt-BR": "Duas estrelas MICHELIN", "pt-PT": "Duas estrelas MICHELIN", pl: "Dwie gwiazdki MICHELIN" },
  Three: { es: "Tres estrellas MICHELIN", "pt-BR": "Três estrelas MICHELIN", "pt-PT": "Três estrelas MICHELIN", pl: "Trzy gwiazdki MICHELIN" },
};

/** Polish counts: 1 osoba, 2 osoby, 5 osób, 22 osoby. */
const few = (n: number) => n % 10 >= 2 && n % 10 <= 4 && !(n % 100 >= 12 && n % 100 <= 14);
const plOf = (n: number, one: string, some: string, many: string) => (n === 1 ? one : few(n) ? some : many);
const num = (s: string, l: Not) => Number(s.replace(/,/g, "")).toLocaleString(l);

type Rule = [RegExp, (m: string[], l: Not) => Say];
const RULES: Rule[] = [
  [/^(One|Two|Three) MICHELIN stars?, (.+)$/, ([, n, g], l) => {
    const year = g.match(/^(\d{4}) guide$/)?.[1];
    const say = (guide: string): Say => ({ ...STARS[n], [l]: `${STARS[n][l]}, ${guide}` });
    return say(year ? { es: `guía ${year}`, "pt-BR": `guia ${year}`, "pt-PT": `guia ${year}`, pl: `przewodnik ${year}` }[l] : where(g, l));
  }],
  [/^Bib Gourmand, MICHELIN Guide (.+)$/, ([, g], l) => ({
    es: `Bib Gourmand, Guía MICHELIN ${where(g, l)}`, "pt-BR": `Bib Gourmand, Guia MICHELIN ${where(g, l)}`,
    "pt-PT": `Bib Gourmand, Guia MICHELIN ${where(g, l)}`, pl: `Bib Gourmand, Przewodnik MICHELIN ${where(g, l)}`,
  })],
  [/^A city favourite, from (.+)$/, ([, by]) => ({ es: `Favorito de la ciudad, según ${by}`, "pt-BR": `Favorito da cidade, segundo ${by}`, "pt-PT": `Favorito da cidade, segundo ${by}`, pl: `Ulubione miejsce w mieście, według ${by}` })],
  [/^A local classic, from (.+)$/, ([, by]) => ({ es: `Un clásico local, según ${by}`, "pt-BR": `Um clássico local, segundo ${by}`, "pt-PT": `Um clássico local, segundo ${by}`, pl: `Lokalny klasyk, według ${by}` })],
  [/^No\. (\d+) on (?:the )?(.+)$/, ([, n, list]) => ({ es: `N.º ${n} en ${list}`, "pt-BR": `Nº ${n} em ${list}`, "pt-PT": `N.º ${n} em ${list}`, pl: `Nr ${n} na liście ${list}` })],
  [/^On (?:the )?(.+)$/, ([, list]) => ({ es: `En la lista ${list}`, "pt-BR": `Na lista ${list}`, "pt-PT": `Na lista ${list}`, pl: `Na liście ${list}` })],
  [/^Loved by (\d+) people on Chili$/, ([, n]) => ({
    es: `Le encanta a ${n} personas en Chili`, "pt-BR": `${n} pessoas amam no Chili`, "pt-PT": `${n} pessoas adoram no Chili`, pl: `Uwielbiane w Chili przez ${n} ${plOf(+n, "osobę", "osoby", "osób")}`,
  })],
  [/^Comes up for (.+?)\. (\d\.\d) on Google from ([\d,]+) people$/, ([, dish, r, n], l) => ({
    es: `Sale al buscar ${dish}. ${crowd(r, n, l)}`, "pt-BR": `Aparece na busca por ${dish}. ${crowd(r, n, l)}`, "pt-PT": `Aparece na pesquisa por ${dish}. ${crowd(r, n, l)}`, pl: `Wyniki dla „${dish}”. ${crowd(r, n, l)}`,
  })],
  [/^(\d\.\d) on Google from ([\d,]+) people$/, ([, r, n], l) => ({ es: crowd(r, n, l), "pt-BR": crowd(r, n, l), "pt-PT": crowd(r, n, l), pl: crowd(r, n, l) })],
  [/^(\S+) had the (.+) and loved it(?: there)?$/, ([, who, dish]) => ({
    es: `${who} pidió ${dish} y le encantó`, "pt-BR": `${who} pediu ${dish} e amou`, "pt-PT": `${who} pediu ${dish} e adorou`, pl: `${who} poleca stąd: ${dish}`,
  })],
  [/^(\S+) and (\d+) more friends? loved it$/, ([, who, n]) => ({
    es: +n === 1 ? `Les encantó a ${who} y a alguien más de tus amigos` : `Les encantó a ${who} y a ${n} amigos más`,
    "pt-BR": +n === 1 ? `${who} e mais uma pessoa amiga amaram` : `${who} e mais ${n} amigos amaram`,
    "pt-PT": +n === 1 ? `${who} e mais uma pessoa amiga adoraram` : `${who} e mais ${n} amigos adoraram`,
    pl: `Zachwyca znajomych: ${who} i jeszcze ${n} ${plOf(+n, "osoba", "osoby", "osób")}`,
  })],
  [/^(\S+) is obsessed with it$/, ([, who]) => ({ es: `Es la obsesión de ${who}`, "pt-BR": `É Obsessão para ${who}`, "pt-PT": `É a obsessão de ${who}`, pl: `${who} ma na tym punkcie obsesję` })],
  [/^(\S+) would go back$/, ([, who]) => ({ es: `${who} volvería`, "pt-BR": `${who} voltaria`, "pt-PT": `${who} voltava lá`, pl: `${who} chętnie tu wróci` })],
];

function crowd(r: string, n: string, l: Not): string {
  const stars = r.replace(".", ","), count = num(n, l);
  return { es: `${stars} en Google, según ${count} personas`, "pt-BR": `${stars} no Google, segundo ${count} pessoas`, "pt-PT": `${stars} no Google, segundo ${count} pessoas`, pl: `${stars} w Google, liczba ocen: ${count}` }[l];
}

const MORE = (n: number): Say => ({
  es: `, y en ${n} ${n === 1 ? "lista" : "listas"} más`, "pt-BR": `, e em mais ${n} ${n === 1 ? "lista" : "listas"}`, "pt-PT": `, e em mais ${n} ${n === 1 ? "lista" : "listas"}`, pl: ` i jeszcze ${n} ${plOf(n, "lista", "listy", "list")}`,
});

export function voteIn(line: string, l: Lang): string {
  if (l === "en") return line;
  const [, main, more] = line.match(/^(.*?)(?:, and (\d+) more lists?)?$/s)!;
  const tail = more ? MORE(Number(more))[l] : "";
  if (WHOLE[main]) return WHOLE[main][l] + tail;
  for (const [is, say] of RULES) {
    const m = main.match(is);
    if (m) return say(m, l)[l] + tail;
  }
  return line;
}

/** Every vote in a plan, ready for the phone. `starred` is said outright, since the words no longer say it in English. */
export function votesIn<S extends { votes: { kind: string; line: string }[] }>(spots: S[], l: Lang): (S & { starred: boolean })[] {
  return spots.map((s) => ({ ...s, starred: s.votes.some((v) => v.kind === "guide" && /\bMICHELIN stars?\b/.test(v.line)), votes: s.votes.map((v) => ({ ...v, line: voteIn(v.line, l) })) }));
}

/** "a table for 8", which no vote speaks to. */
export const tableFor = (n: number, l: Lang) => ({ en: `a table for ${n}`, es: `una mesa para ${n}`, "pt-BR": `uma mesa para ${n}`, "pt-PT": `uma mesa para ${n}`, pl: `stolik na ${n}` })[l];
