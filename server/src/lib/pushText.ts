/**
 * Push alerts in the language the person uses Chili in (User.locale, sent by 1.3.5+ with its push address; older apps read English titles, so they stay English).
 * English stays word for word what it was; Spanish, Portuguese (Brazil and Portugal) and Polish follow the app's own
 * translations. Seasonal and digest pushes are still English only.
 */
export type Lang = "en" | "es" | "pt-BR" | "pt-PT" | "pl";
export type Alert = { title: string; body: string };

/** The best of our languages for an Accept-Language header ("pl-PL,pl;q=0.9,en;q=0.8"). English when none fits. */
export function langFrom(header: string | null | undefined): Lang {
  for (const part of String(header ?? "").split(",")) {
    const tag = part.split(";")[0].trim().toLowerCase();
    if (!tag) continue;
    if (tag.startsWith("es")) return "es";
    if (tag === "pt-pt") return "pt-PT";
    if (tag.startsWith("pt")) return "pt-BR";
    if (tag.startsWith("pl")) return "pl";
    if (tag.startsWith("en")) return "en";
  }
  return "en";
}

export function asLang(x: string | null | undefined): Lang {
  return x === "es" || x === "pt-BR" || x === "pt-PT" || x === "pl" ? x : "en";
}

const someone: Record<Lang, string> = { en: "A friend", es: "Alguien", "pt-BR": "Alguém", "pt-PT": "Alguém", pl: "Ktoś" };
export const yourSpot: Record<Lang, string> = { en: "your spot", es: "tu sitio", "pt-BR": "seu lugar", "pt-PT": "o teu sítio", pl: "twoim miejscu" };
const aSpot: Record<Lang, string> = { en: "a spot", es: "un sitio", "pt-BR": "um lugar", "pt-PT": "um sítio", pl: "jedno miejsce" };

export const firstOf = (name: string | null | undefined, l: Lang, fallback = someone[l]) =>
  (name ?? "").trim().split(/\s+/)[0] || fallback;
const short = (place: string, l: Lang) => {
  const p = place.trim();
  return p.length > 40 ? `${p.slice(0, 39)}…` : p || aSpot[l];
};

/** The five verdicts, as the app has them in each language. */
const VERDICTS: Record<Lang, string[]> = {
  en: ["Never again", "Meh", "Solid", "Would go back", "Obsessed"],
  es: ["Nunca más", "Meh", "Bien", "Volvería", "Obsesión"],
  "pt-BR": ["Nunca mais", "Meh", "Bom", "Voltaria", "Obsessão"],
  "pt-PT": ["Nunca mais", "Meh", "Bom", "Voltava lá", "Obsessão"],
  pl: ["Nigdy więcej", "Meh", "Solidnie", "Wrócę tu", "Obsesja"],
};
const verdictWord = (v: number, l: Lang) => VERDICTS[l][Math.min(5, Math.max(1, v)) - 1];

type T = Record<Lang, Alert>;
const pick = (t: T, l: Lang) => t[l] ?? t.en;

/** A friend's own words: the whole note, or its first sentence if that's short enough to read at a glance. Never cut off half way. */
export function quoted(note: string | null): string | null {
  const tidy = (t: string) => t.replace(/^[\s.,;:"“”]+|[\s.,;:"“”]+$/g, "");
  const flat = (note ?? "").split(/\s+/).filter(Boolean).join(" "), whole = tidy(flat), size = (t: string) => [...t].length;
  const text = size(whole) <= 90 ? whole : tidy(flat.split(/[.!?]/)[0]);
  return size(text) >= 8 && size(text) <= 90 ? `“${text}”${/[!?]$/.test(text) ? "" : "."}` : null;
}

/** "A café in Tiong Bahru." Nothing without an area. */
function sortOf(kind: string, area: string | null, l: Lang): string | null {
  const where = (area ?? "").trim();
  if (!where) return null;
  const i = kind === "bar" ? 2 : kind === "coffee" ? 1 : 0;
  return {
    en: ["A restaurant", "A café", "A bar"][i] + ` in ${where}.`, es: ["Un restaurante", "Un café", "Un bar"][i] + ` en ${where}.`,
    "pt-BR": ["Um restaurante", "Um café", "Um bar"][i] + ` em ${where}.`, "pt-PT": ["Um restaurante", "Um café", "Um bar"][i] + ` em ${where}.`,
    pl: ["Restauracja", "Kawiarnia", "Bar"][i] + `, ${where}.`,
  }[l];
}

/** What's known about a friend's visit, for the lines about one. `yesterday`: where the reader is. */
export type FriendsVisit = { who: string; place: string; verdict: number; kind: string; area: string | null; note: string | null; yesterday: boolean };

export const pushText = {
  friendRequest: (who: string, l: Lang) => pick({
    en: { title: `${who} wants to be friends on Chili`, body: "Say yes and you'll see each other's spots." },
    es: { title: `${who} quiere ser tu amigo en Chili`, body: "Acepta y veréis los sitios del otro." },
    "pt-BR": { title: `${who} quer ser seu amigo no Chili`, body: "Aceite e vocês vão ver os lugares um do outro." },
    "pt-PT": { title: `${who} quer ser teu amigo no Chili`, body: "Aceita e vão ver os sítios um do outro." },
    pl: { title: `${who} chce być twoim znajomym w Chili`, body: "Zaakceptuj, a zobaczycie nawzajem swoje miejsca." },
  }, l),
  friendYes: (who: string, l: Lang) => pick({
    en: { title: `${who} said yes. See their spots.`, body: "Your maps just got bigger." },
    es: { title: `${who} ha aceptado. Mira sus sitios.`, body: "Tu mapa acaba de crecer." },
    "pt-BR": { title: `${who} aceitou. Veja os lugares.`, body: "Seu mapa acabou de crescer." },
    "pt-PT": { title: `${who} aceitou. Vê os sítios.`, body: "O teu mapa acabou de crescer." },
    pl: { title: `${who} zaakceptował(a). Zobacz miejsca.`, body: "Twoja mapa właśnie urosła." },
  }, l),
  friendAdded: (who: string, l: Lang) => pick({
    en: { title: `${who} added you on Chili`, body: "Your maps are officially an item. Go and see where they've been." },
    es: { title: `${who} te ha añadido en Chili`, body: "Vuestros mapas ya van juntos. Mira dónde ha estado." },
    "pt-BR": { title: `${who} adicionou você no Chili`, body: "Seus mapas agora andam juntos. Veja onde essa pessoa já foi." },
    "pt-PT": { title: `${who} adicionou-te no Chili`, body: "Os vossos mapas agora andam juntos. Vê onde já esteve." },
    pl: { title: `${who} dodał(a) cię w Chili`, body: "Wasze mapy są teraz razem. Zobacz, gdzie już był(a)." },
  }, l),
  /** Someone new who came through your invite. Same title as friendAdded: older apps read it. */
  friendJoined: (who: string, n: number, l: Lang) => pick({
    en: { title: `${who} added you on Chili`, body: n === 1 ? "They joined through your invite, the first person you've brought." : `They joined through your invite. That's ${n} people you've brought.` },
    es: { title: `${who} te ha añadido en Chili`, body: n === 1 ? "Se unió con tu invitación. Es la primera persona que traes." : `Se unió con tu invitación. Ya has traído a ${n} personas.` },
    "pt-BR": { title: `${who} adicionou você no Chili`, body: n === 1 ? "Entrou pelo seu convite. É a primeira pessoa que você traz." : `Entrou pelo seu convite. Você já trouxe ${n} pessoas.` },
    "pt-PT": { title: `${who} adicionou-te no Chili`, body: n === 1 ? "Entrou com o teu convite. É a primeira pessoa que trazes." : `Entrou com o teu convite. Já trouxeste ${n} pessoas.` },
    pl: { title: `${who} dodał(a) cię w Chili`, body: n === 1 ? "To pierwsza osoba z twojego zaproszenia." : `Dołączył(a) z twojego zaproszenia. Liczba osób od ciebie: ${n}.` },
  }, l),
  /** Accounts like Instagram's: only sent to people who've chosen public or private, so their app knows these. */
  followed: (who: string, l: Lang) => pick({
    en: { title: `${who} started following you`, body: "Follow back and you're friends." },
    es: { title: `${who} ha empezado a seguirte`, body: "Síguele tú también y seréis amigos." },
    "pt-BR": { title: `${who} começou a seguir você`, body: "Siga de volta e vocês viram amigos." },
    "pt-PT": { title: `${who} começou a seguir-te`, body: "Segue também e ficam amigos." },
    pl: { title: `${who} zaczyna cię obserwować`, body: "Odwzajemnij, a zostaniecie znajomymi." },
  }, l),
  followRequest: (who: string, l: Lang) => pick({
    en: { title: `${who} wants to follow you`, body: "Say yes and they'll see your spots." },
    es: { title: `${who} quiere seguirte`, body: "Acepta y verá tus sitios." },
    "pt-BR": { title: `${who} quer seguir você`, body: "Aceite e essa pessoa vai ver seus lugares." },
    "pt-PT": { title: `${who} quer seguir-te`, body: "Aceita e vai ver os teus sítios." },
    pl: { title: `${who} chce cię obserwować`, body: "Zaakceptuj, a zobaczy twoje miejsca." },
  }, l),
  followYes: (who: string, l: Lang) => pick({
    en: { title: `${who} said yes. See their spots.`, body: "You're following them now." },
    es: { title: `${who} ha aceptado. Mira sus sitios.`, body: "Ya le sigues." },
    "pt-BR": { title: `${who} aceitou. Veja os lugares.`, body: "Agora você segue essa pessoa." },
    "pt-PT": { title: `${who} aceitou. Vê os sítios.`, body: "Já segues esta pessoa." },
    pl: { title: `${who} zaakceptował(a). Zobacz miejsca.`, body: "Teraz obserwujesz tę osobę." },
  }, l),
  joined: (name: string | null | undefined, l: Lang) => {
    const who = firstOf(name, l, { en: "Someone you know", es: "Alguien que conoces", "pt-BR": "Alguém que você conhece", "pt-PT": "Alguém que conheces", pl: "Ktoś, kogo znasz" }[l]);
    return pick({
      en: { title: `${who} just joined Chili`, body: "They're in your contacts. Add them and see where they've been eating." },
      es: { title: `${who} acaba de unirse a Chili`, body: "Está en tus contactos. Añádelo y mira dónde ha estado." },
      "pt-BR": { title: `${who} acabou de entrar no Chili`, body: "Está nos seus contatos. Adicione e veja onde já foi." },
      "pt-PT": { title: `${who} acabou de aderir ao Chili`, body: "Está nos teus contactos. Adiciona e vê onde já esteve." },
      pl: { title: `${who} właśnie dołączył(a) do Chili`, body: "Masz go w kontaktach. Dodaj i zobacz, gdzie bywa." },
    }, l);
  },
  showdownInvite: (who: string, l: Lang) => pick({
    en: { title: `${who} wants to pick a place with you`, body: "Swipe on the spots and the group lands on a winner. About two minutes." },
    es: { title: `${who} quiere elegir un sitio contigo`, body: "Desliza los sitios y el grupo elige ganador. Unos dos minutos." },
    "pt-BR": { title: `${who} quer escolher um lugar com você`, body: "Deslize nos lugares e o grupo escolhe o vencedor. Uns dois minutos." },
    "pt-PT": { title: `${who} quer escolher um sítio contigo`, body: "Desliza nos sítios e o grupo escolhe o vencedor. Uns dois minutos." },
    pl: { title: `${who} chce wybrać z tobą miejsce`, body: "Przesuwaj miejsca, a grupa wybierze zwycięzcę. Jakieś dwie minuty." },
  }, l),
  outing: (who: string, place: string, l: Lang) => {
    const p = short(place, l);
    return pick({
      en: { title: `${who} logged ${p} with you`, body: "Were you there? Say yes, then rate it if you like." },
      es: { title: `${who} ha apuntado ${p} contigo`, body: "¿Estuviste? Di que sí y ponle nota si quieres." },
      "pt-BR": { title: `${who} registrou ${p} com você`, body: "Você estava lá? Diga que sim e avalie se quiser." },
      "pt-PT": { title: `${who} registou ${p} contigo`, body: "Estiveste lá? Diz que sim e avalia, se quiseres." },
      pl: { title: `${who} zapisał(a) ${p} z tobą`, body: "To byłeś(-aś) ty? Potwierdź, a potem oceń, jeśli chcesz." },
    }, l);
  },
  /** Under "<Name> added you": a visit of yours has a name nobody answers to, and it may be them. */
  wereTheyThere: (place: string, l: Lang) => {
    const p = short(place, l);
    return {
      en: `Were they at ${p} with you? Edit that visit, take off the name you typed and pick them.`,
      es: `¿Estuvo contigo en ${p}? Edita esa visita, quita el nombre que escribiste y elige a esta persona.`,
      "pt-BR": `Estava com você em ${p}? Edite essa visita, tire o nome que você digitou e escolha essa pessoa.`,
      "pt-PT": `Esteve contigo em ${p}? Edita essa visita, tira o nome que escreveste e escolhe esta pessoa.`,
      pl: `Czy to osoba, z którą byłeś(-aś) w ${p}? Edytuj wizytę, usuń wpisane imię i wybierz ją z listy.`,
    }[l];
  },
  outingPast: (who: string, l: Lang) => pick({
    en: { title: `${who} linked past visits with you`, body: "Rate them and they're in your Passport too." },
    es: { title: `${who} ha enlazado visitas pasadas contigo`, body: "Puntúalas y también irán a tu Pasaporte." },
    "pt-BR": { title: `${who} vinculou visitas passadas com você`, body: "Avalie e elas entram no seu Passaporte também." },
    "pt-PT": { title: `${who} ligou visitas passadas contigo`, body: "Avalia-as e entram também no teu Passaporte." },
    pl: { title: `${who} połączył(a) z tobą dawne wizyty`, body: "Oceń je, a trafią też do twojego Paszportu." },
  }, l),
  /** A friend you tagged has rated it. What they thought stays out of it. The place has its own line: in the title, iOS cut it off. */
  addedTo: (who: string, place: string, l: Lang) => {
    const body = short(place, l);
    return pick({
      en: { title: `${who} added to your visit`, body },
      es: { title: `${who} ha añadido algo a tu visita`, body },
      "pt-BR": { title: `${who} adicionou algo à sua visita`, body },
      "pt-PT": { title: `${who} acrescentou algo à tua visita`, body },
      pl: { title: `${who}: coś nowego w waszej wizycie`, body },
    }, l);
  },
  /** "Send Priya the tab", to Priya. */
  tabSent: (who: string, amount: string, l: Lang) => pick({
    en: { title: `${who} sent you the tab`, body: `You owe ${amount}. Open the tab to see the bills.` },
    es: { title: `${who} te ha enviado la cuenta`, body: `Debes ${amount}. Abre la cuenta para ver los detalles.` },
    "pt-BR": { title: `${who} enviou a conta para você`, body: `Você deve ${amount}. Abra a conta para ver os detalhes.` },
    "pt-PT": { title: `${who} enviou-te a conta`, body: `Deves ${amount}. Abre a conta para veres os detalhes.` },
    pl: { title: `${who}: wasze rozliczenie`, body: `Do oddania: ${amount}. Otwórz rozliczenia, żeby zobaczyć szczegóły.` },
  }, l),
  /** They say they've paid you back. Only you can say it arrived. */
  tabPaid: (who: string, amount: string, l: Lang) => pick({
    en: { title: `${who} says they've paid you ${amount}`, body: "Open the tab to say you got it, or not yet." },
    es: { title: `${who} dice que te ha pagado ${amount}`, body: "Abre la cuenta y di si te ha llegado o todavía no." },
    "pt-BR": { title: `${who} disse que pagou ${amount} para você`, body: "Abra a conta e diga se chegou ou ainda não." },
    "pt-PT": { title: `${who} diz que te pagou ${amount}`, body: "Abre a conta e diz se chegou ou ainda não." },
    pl: { title: `${who}: „oddane, ${amount}”`, body: "Otwórz rozliczenia i powiedz, czy już doszło." },
  }, l),
  /** "Not yet": you said you'd paid, and it hasn't come. Yours to check. */
  tabNotYet: (who: string, amount: string, l: Lang) => pick({
    en: { title: `${who} hasn't got your payment yet`, body: `${amount} is back on the tab. Open it to see the bills.` },
    es: { title: `Tu pago aún no le ha llegado a ${who}`, body: `${amount} vuelve a estar en la cuenta. Ábrela para ver los detalles.` },
    "pt-BR": { title: `Seu pagamento ainda não chegou para ${who}`, body: `${amount} voltou para a conta. Abra para ver os detalhes.` },
    "pt-PT": { title: `O teu pagamento ainda não chegou a ${who}`, body: `${amount} voltou à conta. Abre-a para veres os detalhes.` },
    pl: { title: `${who}: pieniądze jeszcze nie doszły`, body: `Do oddania znowu: ${amount}. Otwórz rozliczenia, żeby zobaczyć szczegóły.` },
  }, l),
  outingAlready: (who: string, place: string | null | undefined, l: Lang) => {
    const p = place?.trim() || yourSpot[l];
    return pick({
      en: { title: `${who} was at ${p} with you`, body: "You logged it too. One tap links your visits." },
      es: { title: `${who} estuvo en ${p} contigo`, body: "Tú también lo apuntaste. Un toque y quedan enlazadas." },
      "pt-BR": { title: `${who} estava em ${p} com você`, body: "Você também registrou. Um toque liga as visitas." },
      "pt-PT": { title: `${who} esteve em ${p} contigo`, body: "Também registaste. Um toque liga as visitas." },
      pl: { title: `${who} był(a) z tobą w ${p}`, body: "Ty też to zapisałeś. Jedno dotknięcie połączy wizyty." },
    }, l);
  },
  /** A friend loved somewhere they first saw on yours. */
  because: (who: string, place: string, l: Lang) => {
    const p = short(place, l);
    return pick({
      en: { title: `${who} loved ${p}, thanks to you`, body: "They saw it on yours first. Good taste travels." },
      es: { title: `A ${who} le ha encantado ${p} gracias a ti`, body: "Lo vio primero en tu perfil. El buen gusto se contagia." },
      "pt-BR": { title: `${who} amou ${p} graças a você`, body: "Viu primeiro no seu perfil. Bom gosto pega." },
      "pt-PT": { title: `${who} adorou ${p} graças a ti`, body: "Viu primeiro no teu perfil. O bom gosto pega-se." },
      pl: { title: `${who} uwielbia ${p} dzięki tobie`, body: "Najpierw było u ciebie. Dobry gust się udziela." },
    }, l);
  },
  /** A friend went somewhere on your hit list. This one and lovedIt say what the app says (Say.swift), so change both. */
  wentTo: ({ who, place, verdict, note, yesterday }: FriendsVisit, l: Lang) => {
    const p = short(place, l), said = verdictWord(verdict, l), words = quoted(note);
    const line = pick({
      en: { title: `${who} went to ${p}${yesterday ? " yesterday" : ""}`, body: `It's on your hit list, and the verdict was ${said}.` },
      es: { title: yesterday ? `${who} fue ayer a ${p}` : `${who} fue a ${p}`, body: `Está en tu lista de antojos. Su veredicto: ${said}.` },
      "pt-BR": { title: yesterday ? `${who} foi ontem a ${p}` : `${who} foi a ${p}`, body: `Está na sua lista de desejos. O veredito foi: ${said}.` },
      "pt-PT": { title: yesterday ? `${who} foi ontem a ${p}` : `${who} foi a ${p}`, body: `Está na tua lista de desejos. O veredito foi: ${said}.` },
      pl: { title: yesterday ? `${who} i wczorajsza wizyta: ${p}` : `${who} i nowa wizyta: ${p}`, body: `Jest na twojej liście życzeń. Werdykt: ${said}.` },
    }, l);
    return words ? { ...line, body: `${line.body} ${words}` } : line;
  },
  /** A friend loved somewhere in your city that you haven't been to. */
  lovedIt: ({ who, place, verdict, kind, area, note }: FriendsVisit, l: Lang) => {
    const p = short(place, l), most = verdict >= 5;
    const line = pick({
      en: { title: most ? `${who} is obsessed with ${p}` : `${who} would go back to ${p}`, body: "You haven't been yet." },
      es: { title: most ? `${p} es la obsesión de ${who}` : `${who} volvería a ${p}`, body: "Aún no has ido." },
      "pt-BR": { title: most ? `${who} tem obsessão por ${p}` : `${who} voltaria a ${p}`, body: "Você ainda não foi." },
      "pt-PT": { title: most ? `${who} tem uma obsessão: ${p}` : `${who} voltava a ${p}`, body: "Ainda não foste." },
      pl: { title: most ? `${who} ma nową obsesję: ${p}` : `${who} chętnie tu wróci: ${p}`, body: "Jeszcze cię tam nie było." },
    }, l);
    const facts = [sortOf(kind, area, l), quoted(note)].filter(Boolean).join(" ");
    return facts ? { ...line, body: facts } : line;
  },
  chili: (who: string, place: string, l: Lang) => pick({
    en: { title: `${who} liked your visit to ${place}`, body: "Open Chili to see your visit." },
    es: { title: `A ${who} le ha gustado tu visita a ${place}`, body: "Abre Chili para ver tu visita." },
    "pt-BR": { title: `${who} curtiu sua visita a ${place}`, body: "Abra o Chili para ver sua visita." },
    "pt-PT": { title: `${who} gostou da tua visita a ${place}`, body: "Abre o Chili para veres a tua visita." },
    pl: { title: `${who} polubił(a) twoją wizytę w ${place}`, body: "Otwórz Chili, żeby zobaczyć swoją wizytę." },
  }, l),
  comment: (who: string, place: string, reply: boolean, quote: string, l: Lang) => ({
    title: reply
      ? { en: `${who} replied on ${place}`, es: `${who} ha respondido en ${place}`, "pt-BR": `${who} respondeu em ${place}`, "pt-PT": `${who} respondeu em ${place}`, pl: `${who} odpowiedział(a) przy ${place}` }[l]
      : { en: `${who} on ${place}`, es: `${who} sobre ${place}`, "pt-BR": `${who} sobre ${place}`, "pt-PT": `${who} sobre ${place}`, pl: `${who} o ${place}` }[l],
    body: quote,
  }),
  // Chats about places. A message is its own words, under the sender's name.
  chatPlace: (who: string, place: string, l: Lang) => pick({
    en: { title: `${who} sent you ${place}`, body: "Want to go?" },
    es: { title: `${who} te ha enviado ${place}`, body: "¿Te apuntas?" },
    "pt-BR": { title: `${who} mandou ${place} para você`, body: "Vamos?" },
    "pt-PT": { title: `${who} enviou-te ${place}`, body: "Vamos?" },
    pl: { title: `${who} przesyła ci: ${place}`, body: "Idziemy?" },
  }, l),
  chatBoth: (who: string, place: string, l: Lang) => pick({
    en: { title: `${who} wants to go too`, body: `${place}. Now pick a day.` },
    es: { title: `${who} también quiere ir`, body: `${place}. Ahora elegid un día.` },
    "pt-BR": { title: `${who} também quer ir`, body: `${place}. Agora escolham um dia.` },
    "pt-PT": { title: `${who} também quer ir`, body: `${place}. Agora escolham um dia.` },
    pl: { title: `${who} też chce iść`, body: `${place}. Teraz wybierzcie dzień.` },
  }, l),
  /** A yes to a day that's picked already. */
  chatComing: (who: string, place: string, when: string, l: Lang) => ({
    title: { en: `${who} is coming`, es: `${who} se apunta`, "pt-BR": `${who} vai`, "pt-PT": `${who} vai`, pl: `${who} też idzie` }[l],
    body: `${place}, ${when}`,
  }),
  chatDay: (who: string, place: string, when: string, l: Lang) => pick({
    en: { title: `${place}, ${when}`, body: `${who} picked the day. Change it if it doesn't suit you.` },
    es: { title: `${place}, ${when}`, body: `${who} ha elegido el día. Cámbialo si no te va bien.` },
    "pt-BR": { title: `${place}, ${when}`, body: `${who} escolheu o dia. Mude se não der para você.` },
    "pt-PT": { title: `${place}, ${when}`, body: `${who} escolheu o dia. Muda-o se não te der jeito.` },
    pl: { title: `${place}, ${when}`, body: `${who} proponuje ten dzień. Zmień go, jeśli ci nie pasuje.` },
  }, l),
  /** The plan is gone, so it says which one and when it would have been. */
  chatOff: (who: string, place: string, when: string, l: Lang) => ({
    title: { en: `${who} called off ${place}`, es: `${who} ha cancelado ${place}`, "pt-BR": `${who} cancelou ${place}`, "pt-PT": `${who} cancelou ${place}`, pl: `${who} odwołuje ${place}` }[l],
    body: when,
  }),
  // Titles, or the words after a crew's name. Each starts with who, so a crew's alert never says the name twice.
  chatVote: (who: string, when: string | null, l: Lang) => ({
    en: when ? `${who} asks where to go on ${when}.` : `${who} asks where to go.`,
    es: when ? `${who} pregunta adónde ir el ${when}.` : `${who} pregunta adónde ir.`,
    "pt-BR": when ? `${who} pergunta aonde ir: ${when}.` : `${who} pergunta aonde ir.`,
    "pt-PT": when ? `${who} pergunta onde ir: ${when}.` : `${who} pergunta onde ir.`,
    pl: when ? `${who} pyta, dokąd idziecie: ${when}.` : `${who} pyta, dokąd idziecie.`,
  })[l],
  chatWon: (l: Lang) => ({ en: "The vote's in.", es: "Ya está decidido.", "pt-BR": "A votação acabou.", "pt-PT": "A votação acabou.", pl: "Głosy policzone." })[l],
  chatTrip: (who: string, l: Lang) => ({ en: `${who} sent a trip`, es: `${who} ha enviado un viaje`, "pt-BR": `${who} mandou uma viagem`, "pt-PT": `${who} enviou uma viagem`, pl: `${who} przesyła podróż` })[l],
  chatStop: (who: string, place: string, l: Lang) => ({ en: `${who} added ${place}`, es: `${who} ha añadido ${place}`, "pt-BR": `${who} adicionou ${place}`, "pt-PT": `${who} adicionou ${place}`, pl: `${who} dodaje: ${place}` })[l],
  crewChat: (who: string, crew: string, l: Lang) => pick({
    en: { title: `${who} started a chat in "${crew}"`, body: "Open the chat to read it." },
    es: { title: `${who} ha abierto un chat en "${crew}"`, body: "Abre el chat para leerlo." },
    "pt-BR": { title: `${who} abriu uma conversa em "${crew}"`, body: "Abra a conversa para ler." },
    "pt-PT": { title: `${who} abriu uma conversa em "${crew}"`, body: "Abre a conversa para a leres." },
    pl: { title: `${who} zaczyna rozmowę w „${crew}”`, body: "Otwórz rozmowę, żeby ją przeczytać." },
  }, l),
  crew: (who: string, crew: string, l: Lang) => pick({
    en: { title: `${who} put you in "${crew}"`, body: "Your crew's list, map and whose turn it is to pick, all in one place." },
    es: { title: `${who} te ha metido en "${crew}"`, body: "La lista de tu grupo, el mapa y a quién le toca elegir, todo junto." },
    "pt-BR": { title: `${who} colocou você em "${crew}"`, body: "A lista da turma, o mapa e de quem é a vez de escolher, tudo junto." },
    "pt-PT": { title: `${who} pôs-te em "${crew}"`, body: "A lista do grupo, o mapa e de quem é a vez de escolher, tudo junto." },
    pl: { title: `${who} dodał(a) cię do „${crew}”`, body: "Lista ekipy, mapa i czyja kolej wybierać, wszystko w jednym miejscu." },
  }, l),
  crewJoined: (who: string, crew: string, l: Lang) => pick({
    en: { title: `${who} joined "${crew}"`, body: "They came in through your link, and you're friends now." },
    es: { title: `${who} ya está en "${crew}"`, body: "Ha entrado con tu enlace y ahora sois amigos." },
    "pt-BR": { title: `${who} entrou em "${crew}"`, body: "Entrou pelo seu link, e agora vocês são amigos." },
    "pt-PT": { title: `${who} entrou em "${crew}"`, body: "Entrou pelo teu link e agora são amigos." },
    pl: { title: `${who} jest już w „${crew}”`, body: "Z twojego linku. Teraz jesteście znajomymi." },
  }, l),
  usernameChanged: (name: string, l: Lang) => pick({
    en: { title: `You're @${name} now`, body: "The change you asked for is done. Friends find you by the new one." },
    es: { title: `Ahora eres @${name}`, body: "El cambio que pediste ya está hecho. Tus amigos te encuentran con el nuevo." },
    "pt-BR": { title: `Agora você é @${name}`, body: "A mudança que você pediu está feita. Seus amigos acham você pelo novo nome." },
    "pt-PT": { title: `Agora és @${name}`, body: "A alteração que pediste está feita. Os teus amigos encontram-te pelo novo nome." },
    pl: { title: `Teraz to @${name}`, body: "Zmiana, o którą prosiłeś(-aś), jest gotowa. Znajomi znajdą cię pod nową nazwą." },
  }, l),
  listInvite: (who: string, list: string, l: Lang) => pick({
    en: { title: `${who} wants your help with "${list}"`, body: "Add the places you'd go. It's a list you both edit now." },
    es: { title: `${who} quiere tu ayuda con "${list}"`, body: "Añade los sitios a los que irías. Ahora la editáis los dos." },
    "pt-BR": { title: `${who} quer sua ajuda com "${list}"`, body: "Adicione os lugares aonde você iria. Agora vocês dois editam a lista." },
    "pt-PT": { title: `${who} quer a tua ajuda com "${list}"`, body: "Adiciona os sítios onde irias. Agora editam a lista os dois." },
    pl: { title: `${who} prosi o pomoc z „${list}”`, body: "Dodaj miejsca, do których byś poszedł. Teraz edytujecie listę razem." },
  }, l),
  listAdded: (who: string, name: string, more: number, list: string, l: Lang) => {
    const what = more === 0 ? name : {
      en: `${name} and ${more} more`, es: `${name} y ${more} más`, "pt-BR": `${name} e mais ${more}`, "pt-PT": `${name} e mais ${more}`, pl: `${name} i ${more} więcej`,
    }[l];
    return pick({
      en: { title: `${who} added ${what}`, body: `to "${list}"` },
      es: { title: `${who} ha añadido ${what}`, body: `a "${list}"` },
      "pt-BR": { title: `${who} adicionou ${what}`, body: `em "${list}"` },
      "pt-PT": { title: `${who} adicionou ${what}`, body: `a "${list}"` },
      pl: { title: `${who} dodał(a) ${what}`, body: `do „${list}”` },
    }, l);
  },
};
