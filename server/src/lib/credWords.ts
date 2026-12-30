import type { Lang } from "./pushText.js";

/**
 * The creds (lib/creds.ts) in the app's other languages: title and joke for each rung, in the same order as the English
 * levels, and the sentence that says what's true. Written so nothing depends on the reader's gender, and so the Polish
 * needs no plural forms. The names of the lists stay as their owners write them.
 */
type Other = Exclude<Lang, "en">;
type Rung = [title: string, quip: string];

const RUNGS: Record<Other, Record<string, Rung[]>> = {
  es: {
    bars: [
      ["Primeros pasos en la barra", "El resto de la lista ya está sobre aviso."],
      ["Ojo crítico para los cócteles", "Has empezado a juzgar la decoración de las copas."],
      ["Esnob de bares con diploma", "En la barra ya te saludan con lo de siempre."],
      ["Beber a nivel profesional, sin sueldo", "Tu hígado querría hablar contigo."],
    ],
    tables: [
      ["Turista del menú degustación", "Le hiciste una foto al pan. Lo vimos."],
      ["Habitual del aperitivo del chef", "Platos pequeños, opiniones grandes."],
      ["Alta cocina de por vida", "Sabes qué es un prepostre, y tienes comentarios."],
      ["La peor pesadilla de cualquier chef", "Las cocinas de la lista temen las notas de tu móvil."],
    ],
    coffee: [
      ["Curiosidad por el grano", "El café instantáneo ha muerto para ti."],
      ["Peregrinaje al flat white", "Has dicho “fruta de hueso” hablando de una bebida. En voz alta."],
      ["Insoportable con el café", "Los baristas cogen aire cuando entras."],
      ["Sangre de origen único", "Llevas años sin tomar un mal café. Ya te has encargado de ello."],
    ],
    stars: [
      ["Coleccionista de estrellas", "Los de los neumáticos estarían orgullosos."],
      ["Ver las estrellas, a nivel profesional", "Ya no miras los precios. Qué valor."],
    ],
    globe: [
      ["Gourmet con jet lag", "Tu pasaporte es sobre todo migas."],
      ["Muchos vuelos, muchas cenas", "Las aerolíneas deberían darte puntos por esto."],
    ],
  },
  "pt-BR": {
    bars: [
      ["Primeiros passos no balcão", "O resto da lista já foi avisado."],
      ["Olhar crítico para coquetéis", "Você começou a julgar a decoração dos drinques."],
      ["Esnobe de bar com diploma", "No balcão, já cumprimentam você com o de sempre."],
      ["Beber em nível profissional, sem salário", "Seu fígado quer ter uma conversa."],
    ],
    tables: [
      ["Turista de menu degustação", "Você tirou foto do pão. A gente viu."],
      ["Presença certa no amuse-bouche", "Pratos pequenos, opiniões grandes."],
      ["Alta gastronomia para a vida toda", "Você sabe o que é uma pré-sobremesa, e tem comentários."],
      ["O pior pesadelo de qualquer chef", "As cozinhas da lista temem as notas do seu celular."],
    ],
    coffee: [
      ["Curiosidade pelo grão", "O café solúvel morreu para você."],
      ["Peregrinação ao flat white", "Você já disse “frutas de caroço” sobre uma bebida. Em voz alta."],
      ["Insuportável quando o assunto é café", "Os baristas respiram fundo quando você entra."],
      ["Sangue de origem única", "Faz anos que você não toma um café ruim. Você cuidou disso."],
    ],
    stars: [
      ["Coleção de estrelas", "O pessoal dos pneus ficaria orgulhoso."],
      ["Ver estrelas, em nível profissional", "Você parou de olhar os preços. Que coragem."],
    ],
    globe: [
      ["Gourmet com jet lag", "Seu passaporte é quase todo migalhas."],
      ["Muitos voos, muitos jantares", "As companhias aéreas deviam dar pontos por isso."],
    ],
  },
  "pt-PT": {
    bars: [
      ["Primeiros passos ao balcão", "O resto da lista já foi avisado."],
      ["Olhar crítico para cocktails", "Já começaste a julgar a decoração dos copos."],
      ["Snobe de bares com diploma", "Ao balcão, já te cumprimentam com o do costume."],
      ["Beber a nível profissional, sem ordenado", "O teu fígado quer ter uma conversa."],
    ],
    tables: [
      ["Turista do menu de degustação", "Tiraste uma fotografia ao pão. Nós vimos."],
      ["Presença certa no amuse-bouche", "Pratos pequenos, opiniões grandes."],
      ["Alta cozinha para toda a vida", "Sabes o que é uma pré-sobremesa, e tens comentários."],
      ["O pior pesadelo de qualquer chef", "As cozinhas da lista temem as notas do teu telemóvel."],
    ],
    coffee: [
      ["Curiosidade pelo grão", "O café solúvel morreu para ti."],
      ["Peregrinação ao flat white", "Já disseste “fruta de caroço” sobre uma bebida. Em voz alta."],
      ["Insuportável quando o assunto é café", "Os baristas respiram fundo quando entras."],
      ["Sangue de origem única", "Há anos que não bebes um mau café. Trataste disso."],
    ],
    stars: [
      ["Coleção de estrelas", "O pessoal dos pneus ficaria orgulhoso."],
      ["Ver estrelas, a nível profissional", "Deixaste de olhar para os preços. Que coragem."],
    ],
    globe: [
      ["Gourmet com jet lag", "O teu passaporte é quase só migalhas."],
      ["Muitos voos, muitos jantares", "As companhias aéreas deviam dar-te pontos por isto."],
    ],
  },
  pl: {
    bars: [
      ["Barowa ciekawość", "Reszta listy już wie, że nadchodzisz."],
      ["Krytyczne oko do koktajli", "Zaczynasz oceniać dekoracje w kieliszkach."],
      ["Barowe snobstwo z dyplomem", "Za barem witają cię tym, co zwykle."],
      ["Picie na poziomie zawodowym, bez pensji", "Twoja wątroba prosi o rozmowę."],
    ],
    tables: [
      ["Turystyka degustacyjna", "Zdjęcie chleba też było. Widzieliśmy."],
      ["Stałe miejsce przy amuse-bouche", "Małe talerze, wielkie opinie."],
      ["Fine dining na całe życie", "Wiesz, co to predeser, i masz uwagi."],
      ["Najgorszy koszmar każdego szefa kuchni", "Kuchnie z listy boją się notatek w twoim telefonie."],
    ],
    coffee: [
      ["Ziarno ciekawości", "Rozpuszczalna już dla ciebie nie istnieje."],
      ["Pielgrzymka po flat white", "Zdarzyło ci się powiedzieć o kawie „owoce pestkowe”. Na głos."],
      ["Nie do zniesienia w sprawach kawy", "Bariści biorą głęboki oddech, gdy wchodzisz."],
      ["Krew z jednej plantacji", "Od lat ani jednej złej kawy. Pilnujesz tego."],
    ],
    stars: [
      ["Kolekcja gwiazdek", "Ci od opon byliby dumni."],
      ["Gwiazdy w oczach, zawodowo", "Na ceny już nie patrzysz. Odważnie."],
    ],
    globe: [
      ["Smakosz z jet lagiem", "Twój paszport to głównie okruszki."],
      ["Dużo lotów, dużo kolacji", "Linie lotnicze powinny dawać za to punkty."],
    ],
  },
};

/** What the numbers count, per family: [one, many]. Polish uses the many form as a label before the number. */
const NOUNS: Record<Other, Record<string, [string, string]>> = {
  es: { bars: ["Un bar", "bares"], tables: ["Un restaurante", "restaurantes"], coffee: ["Una cafetería", "cafeterías"], stars: ["Un restaurante con estrella MICHELIN", "restaurantes con estrella MICHELIN"] },
  "pt-BR": { bars: ["Um bar", "bares"], tables: ["Um restaurante", "restaurantes"], coffee: ["Um café", "cafés"], stars: ["Um restaurante com estrela MICHELIN", "restaurantes com estrela MICHELIN"] },
  "pt-PT": { bars: ["Um bar", "bares"], tables: ["Um restaurante", "restaurantes"], coffee: ["Um café", "cafés"], stars: ["Um restaurante com estrela MICHELIN", "restaurantes com estrela MICHELIN"] },
  pl: { bars: ["Bar", "Bary"], tables: ["Restauracja", "Restauracje"], coffee: ["Kawiarnia", "Kawiarnie"], stars: ["Restauracja z gwiazdką MICHELIN", "Restauracje z gwiazdką MICHELIN"] },
};

type Facts = { count: number; cities: boolean; only?: { name: string; city: string }; list: { title: string; been: number }; lists: number };

function fact(l: Other, family: string, f: Facts): string {
  const { count, list } = f, [one, many] = NOUNS[l][family] ?? ["", ""], all = f.lists === 1;
  switch (l) {
    case "es":
      if (f.cities) return `Sitios de las listas de los mejores en ${count} ciudades.`;
      if (f.only) return `${one} de las listas de los mejores: ${f.only.name}, ${f.only.city}.`;
      return `${count} ${many} de las listas de los mejores, ${all ? "todo" : list.been} de ${list.title}.`;
    case "pt-BR":
      if (f.cities) return `Lugares das listas dos melhores em ${count} cidades.`;
      if (f.only) return `${one} das listas dos melhores: ${f.only.name}, ${f.only.city}.`;
      return `${count} ${many} das listas dos melhores, ${all ? "tudo" : list.been} de ${list.title}.`;
    case "pt-PT":
      if (f.cities) return `Sítios das listas dos melhores em ${count} cidades.`;
      if (f.only) return `${one} das listas dos melhores: ${f.only.name}, ${f.only.city}.`;
      return `${count} ${many} das listas dos melhores, ${all ? "tudo" : list.been} de ${list.title}.`;
    case "pl":
      if (f.cities) return `Miejsca z list najlepszych, liczba miast: ${count}.`;
      if (f.only) return `${one} z list najlepszych: ${f.only.name}, ${f.only.city}.`;
      return `${many} z list najlepszych: ${count}, ${all ? "wszystko" : `w tym ${list.been}`} z ${list.title}.`;
  }
}

/** A cred's words in this language, or null for English (and for a rung nobody has translated yet). */
export function credWords(l: Lang, family: string, rung: number, f: Facts): { title: string; quip: string; fact: string } | null {
  if (l === "en") return null;
  const r = RUNGS[l][family]?.[rung];
  return r ? { title: r[0], quip: r[1], fact: fact(l, family, f) } : null;
}
