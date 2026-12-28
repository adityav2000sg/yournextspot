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

type T = Record<Lang, Alert>;
const pick = (t: T, l: Lang) => t[l] ?? t.en;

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
    en: { title: `${who} started a Showdown. Join?`, body: "Swipe on the spots and the group lands on a winner. About two minutes." },
    es: { title: `${who} ha empezado un Showdown. ¿Te unes?`, body: "Desliza los sitios y el grupo elige ganador. Unos dos minutos." },
    "pt-BR": { title: `${who} começou um Showdown. Bora?`, body: "Deslize nos lugares e o grupo escolhe o vencedor. Uns dois minutos." },
    "pt-PT": { title: `${who} começou um Showdown. Alinha?`, body: "Desliza nos sítios e o grupo escolhe o vencedor. Uns dois minutos." },
    pl: { title: `${who} odpalił(a) Showdown. Dołączysz?`, body: "Przesuwaj miejsca, a grupa wybierze zwycięzcę. Jakieś dwie minuty." },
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
  outingPast: (who: string, l: Lang) => pick({
    en: { title: `${who} linked past visits with you`, body: "Rate them and they're in your Passport too." },
    es: { title: `${who} ha enlazado visitas pasadas contigo`, body: "Puntúalas y también irán a tu Pasaporte." },
    "pt-BR": { title: `${who} vinculou visitas passadas com você`, body: "Avalie e elas entram no seu Passaporte também." },
    "pt-PT": { title: `${who} ligou visitas passadas contigo`, body: "Avalia-as e entram também no teu Passaporte." },
    pl: { title: `${who} połączył(a) z tobą dawne wizyty`, body: "Oceń je, a trafią też do twojego Paszportu." },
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
  chili: (who: string, place: string, l: Lang) => pick({
    en: { title: `${who} liked your visit to ${place}`, body: "Your take is going down well." },
    es: { title: `A ${who} le ha gustado tu visita a ${place}`, body: "Tu opinión está gustando." },
    "pt-BR": { title: `${who} curtiu sua visita a ${place}`, body: "Sua opinião está fazendo sucesso." },
    "pt-PT": { title: `${who} gostou da tua visita a ${place}`, body: "A tua opinião está a agradar." },
    pl: { title: `${who} polubił(a) twoją wizytę w ${place}`, body: "Twoja opinia się podoba." },
  }, l),
  comment: (who: string, place: string, reply: boolean, quote: string, l: Lang) => ({
    title: reply
      ? { en: `${who} replied on ${place}`, es: `${who} ha respondido en ${place}`, "pt-BR": `${who} respondeu em ${place}`, "pt-PT": `${who} respondeu em ${place}`, pl: `${who} odpowiedział(a) przy ${place}` }[l]
      : { en: `${who} on ${place}`, es: `${who} sobre ${place}`, "pt-BR": `${who} sobre ${place}`, "pt-PT": `${who} sobre ${place}`, pl: `${who} o ${place}` }[l],
    body: quote,
  }),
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
  planAnswered: (who: string, l: Lang) => pick({
    en: { title: `${who} answered your plan`, body: "See what they're up for." },
    es: { title: `${who} ha respondido a tu plan`, body: "Mira qué le apetece." },
    "pt-BR": { title: `${who} respondeu ao seu plano`, body: "Veja o que essa pessoa quer." },
    "pt-PT": { title: `${who} respondeu ao teu plano`, body: "Vê o que lhe apetece." },
    pl: { title: `${who} odpowiedział(a) na twój plan`, body: "Zobacz, na co ma ochotę." },
  }, l),
  planChosen: (who: string, place: string, l: Lang) => pick({
    en: { title: `It's ${place}`, body: `${who} picked the place. The time's in the plan.` },
    es: { title: `Vamos a ${place}`, body: `${who} ha elegido el sitio. La hora está en el plan.` },
    "pt-BR": { title: `Vai ser ${place}`, body: `${who} escolheu o lugar. O horário está no plano.` },
    "pt-PT": { title: `Vai ser ${place}`, body: `${who} escolheu o sítio. A hora está no plano.` },
    pl: { title: `Idziemy: ${place}`, body: `${who} wybrał(a) miejsce. Godzina jest w planie.` },
  }, l),
};
