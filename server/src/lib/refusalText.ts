import type { RequestHandler } from "express";
import { langFrom, type Lang } from "./pushText.js";

/**
 * What the app shows when the server says no, in the phone's language. The routes keep writing English; this puts the
 * ones people meet, and the app has no translation for, into the other languages on the way out.
 *
 * Never add a refusal an app reads instead of showing: the ones with "taken", "switched on", "signed in", "finished",
 * "wrong", "editor", "admin" or "forbidden" in them, and "Signed out.", "Not signed in." and "Account not found."
 */
type Say = Record<Exclude<Lang, "en">, string>;

export const REFUSALS: Record<string, Say> = {
  "Chats are off for now. Try again later.": { es: "Los chats están desactivados por ahora. Prueba más tarde.", "pt-BR": "Os chats estão desativados por enquanto. Tente mais tarde.", "pt-PT": "Os chats estão desligados por agora. Tenta mais tarde.", pl: "Czaty są na razie wyłączone. Spróbuj później." },
  // What people are saying, and receipts.
  "You've reached today's limit. Please try again tomorrow.": { es: "Has llegado al límite de hoy. Prueba otra vez mañana.", "pt-BR": "Você chegou ao limite de hoje. Tente de novo amanhã.", "pt-PT": "Chegaste ao limite de hoje. Tenta de novo amanhã.", pl: "To już dzisiejszy limit. Spróbuj ponownie jutro." },
  "You've tried too many times. Please wait a few minutes.": { es: "Demasiados intentos. Espera unos minutos.", "pt-BR": "Muitas tentativas. Espere alguns minutos.", "pt-PT": "Demasiadas tentativas. Espera uns minutos.", pl: "Za dużo prób. Odczekaj kilka minut." },
  "Busy today. Try again tomorrow.": { es: "Hoy hay mucha demanda. Prueba otra vez mañana.", "pt-BR": "Hoje está muito cheio. Tente de novo amanhã.", "pt-PT": "Hoje há muita procura. Tenta de novo amanhã.", pl: "Dziś jest duży ruch. Spróbuj ponownie jutro." },
  "That photo didn't come through.": { es: "Esa foto no llegó bien.", "pt-BR": "Essa foto não chegou direito.", "pt-PT": "Essa fotografia não chegou bem.", pl: "To zdjęcie nie dotarło." },
  "We can't read any more receipts today. Type it in, or try again tomorrow.": { es: "Hoy ya no podemos leer más recibos. Escríbelo a mano o prueba mañana.", "pt-BR": "Hoje não dá para ler mais recibos. Digite você mesmo ou tente amanhã.", "pt-PT": "Hoje já não conseguimos ler mais recibos. Escreve à mão ou tenta amanhã.", pl: "Dziś nie odczytamy już więcej paragonów. Wpisz dane ręcznie albo spróbuj jutro." },
  // Profile photo.
  "That photo is too big. Try another.": { es: "Esa foto es demasiado grande. Prueba con otra.", "pt-BR": "Essa foto é grande demais. Tente outra.", "pt-PT": "Essa fotografia é demasiado grande. Tenta outra.", pl: "To zdjęcie jest za duże. Spróbuj z innym." },
  "That photo didn't come through. Try another.": { es: "Esa foto no llegó bien. Prueba con otra.", "pt-BR": "Essa foto não chegou direito. Tente outra.", "pt-PT": "Essa fotografia não chegou bem. Tenta outra.", pl: "To zdjęcie nie dotarło. Spróbuj z innym." },
  // Comments and reports.
  "Comments are 1 to 280 characters.": { es: "Los comentarios tienen de 1 a 280 caracteres.", "pt-BR": "Os comentários têm de 1 a 280 caracteres.", "pt-PT": "Os comentários têm de 1 a 280 caracteres.", pl: "Komentarz może mieć od 1 do 280 znaków." },
  "That comment isn't there any more.": { es: "Ese comentario ya no está.", "pt-BR": "Esse comentário não existe mais.", "pt-PT": "Esse comentário já não existe.", pl: "Tego komentarza już nie ma." },
  "That comment is no longer there.": { es: "Ese comentario ya no está.", "pt-BR": "Esse comentário não existe mais.", "pt-PT": "Esse comentário já não existe.", pl: "Tego komentarza już nie ma." },
  "That post is no longer available.": { es: "Esa publicación ya no está disponible.", "pt-BR": "Essa publicação não está mais disponível.", "pt-PT": "Essa publicação já não está disponível.", pl: "Ten wpis nie jest już dostępny." },
  "Your account can't comment or give chilis right now. Write to Chili support if you think this is a mistake.": { es: "Tu cuenta no puede comentar ni dar me gusta ahora mismo. Escribe al equipo de ayuda de Chili si crees que es un error.", "pt-BR": "Sua conta não pode comentar nem curtir agora. Escreva para o suporte do Chili se achar que é um engano.", "pt-PT": "A tua conta não pode comentar nem pôr gostos neste momento. Escreve ao apoio do Chili se achas que é um engano.", pl: "Z tego konta nie można teraz komentować ani dawać polubień. Jeśli to pomyłka, napisz do pomocy Chili." },
  "Your account can't share with other people on Chili. Your own places are still yours. Write to Chili support if you think this is a mistake.": { es: "Tu cuenta no puede compartir con otras personas en Chili. Tus sitios siguen siendo tuyos. Escribe al equipo de ayuda de Chili si crees que es un error.", "pt-BR": "Sua conta não pode compartilhar com outras pessoas no Chili. Seus lugares continuam sendo seus. Escreva para o suporte do Chili se achar que é um engano.", "pt-PT": "A tua conta não pode partilhar com outras pessoas no Chili. Os teus sítios continuam a ser teus. Escreve ao apoio do Chili se achas que é um engano.", pl: "To konto nie może niczego udostępniać innym w Chili. Twoje miejsca nadal są twoje. Jeśli to pomyłka, napisz do pomocy Chili." },
  // Signing up.
  "Accounts are for people aged 16 and over. What you log stays on this phone.": { es: "Las cuentas son para mayores de 16 años. Lo que apuntes se queda en este teléfono.", "pt-BR": "As contas são para pessoas a partir de 16 anos. O que você registrar fica neste celular.", "pt-PT": "As contas são para pessoas a partir dos 16 anos. O que registares fica neste telemóvel.", pl: "Konta są dla osób od 16 lat. To, co zapiszesz, zostanie na tym telefonie." },
  // Reels sent to @chili.app.
  "This isn't ready yet. Try again later.": { es: "Todavía no está listo. Prueba más tarde.", "pt-BR": "Ainda não está pronto. Tente mais tarde.", "pt-PT": "Ainda não está pronto. Tenta mais tarde.", pl: "To jeszcze nie jest gotowe. Spróbuj później." },
  "That's a lot of tries for one day. Try again tomorrow.": { es: "Son muchos intentos para un día. Prueba otra vez mañana.", "pt-BR": "São muitas tentativas para um dia. Tente de novo amanhã.", "pt-PT": "São muitas tentativas para um dia. Tenta outra vez amanhã.", pl: "To dużo prób jak na jeden dzień. Spróbuj jutro." },
  // Chats about places.
  "That message isn't there any more.": { es: "Ese mensaje ya no está.", "pt-BR": "Essa mensagem não existe mais.", "pt-PT": "Essa mensagem já não existe.", pl: "Tej wiadomości już nie ma." },
  "You two need to be friends on Chili to chat.": { es: "Tenéis que ser amigos en Chili para chatear.", "pt-BR": "Vocês precisam ser amigos no Chili para conversar.", "pt-PT": "Têm de ser amigos no Chili para conversar.", pl: "Żeby rozmawiać, musicie być znajomymi w Chili." },
  "Your account can't send messages right now. Write to Chili support if you think this is a mistake.": { es: "Tu cuenta no puede enviar mensajes ahora mismo. Escribe al equipo de ayuda de Chili si crees que es un error.", "pt-BR": "Sua conta não pode enviar mensagens agora. Escreva para o suporte do Chili se achar que é um engano.", "pt-PT": "A tua conta não pode enviar mensagens neste momento. Escreve ao apoio do Chili se achas que é um engano.", pl: "Z tego konta nie można teraz wysyłać wiadomości. Jeśli to pomyłka, napisz do pomocy Chili." },
  "They can't get chats yet. Send it as a link for now.": { es: "Aún no puede recibir chats. De momento, envíalo como enlace.", "pt-BR": "Essa pessoa ainda não pode receber conversas. Por enquanto, mande como link.", "pt-PT": "Essa pessoa ainda não pode receber conversas. Por agora, envia como link.", pl: "Ta osoba nie może jeszcze dostawać wiadomości. Na razie wyślij link." },
  "Chats aren't open in your country yet.": { es: "Los chats aún no están disponibles en tu país.", "pt-BR": "As conversas ainda não estão disponíveis no seu país.", "pt-PT": "As conversas ainda não estão disponíveis no teu país.", pl: "Czaty nie działają jeszcze w twoim kraju." },
  "That place isn't in your chat any more.": { es: "Ese sitio ya no está en vuestro chat.", "pt-BR": "Esse lugar não está mais na conversa.", "pt-PT": "Esse sítio já não está na conversa.", pl: "Tego miejsca nie ma już w rozmowie." },
  "Messages are 1 to 1,000 characters.": { es: "Los mensajes tienen de 1 a 1000 caracteres.", "pt-BR": "As mensagens têm de 1 a 1.000 caracteres.", "pt-PT": "As mensagens têm de 1 a 1000 caracteres.", pl: "Wiadomość może mieć od 1 do 1000 znaków." },
  "You can edit a message for 15 minutes.": { es: "Puedes editar un mensaje durante 15 minutos.", "pt-BR": "Você pode editar uma mensagem por 15 minutos.", "pt-PT": "Podes editar uma mensagem durante 15 minutos.", pl: "Wiadomość można edytować przez 15 minut." },
  "Only the person who wrote it can edit it.": { es: "Solo quien lo escribió puede editarlo.", "pt-BR": "Só quem escreveu pode editar.", "pt-PT": "Só quem escreveu pode editar.", pl: "Edytować może tylko autor." },
  "That didn't work. Try again.": { es: "No ha funcionado. Inténtalo otra vez.", "pt-BR": "Não deu certo. Tente de novo.", "pt-PT": "Não resultou. Tenta outra vez.", pl: "Nie udało się. Spróbuj jeszcze raz." },
  "Only the person who wrote it can take it back.": { es: "Solo quien lo escribió puede retirarlo.", "pt-BR": "Só quem escreveu pode apagar.", "pt-PT": "Só quem escreveu a pode apagar.", pl: "Cofnąć może tylko autor wiadomości." },
  "Join the crew's chat first.": { es: "Entra primero en el chat de la pandilla.", "pt-BR": "Entre primeiro na conversa da turma.", "pt-PT": "Entra primeiro na conversa do grupo.", pl: "Najpierw dołącz do czatu ekipy." },
  "That vote isn't there any more.": { es: "Esa votación ya no está.", "pt-BR": "Essa votação não existe mais.", "pt-PT": "Essa votação já não existe.", pl: "Tego głosowania już nie ma." },
  "That trip isn't in the chat any more.": { es: "Ese viaje ya no está en el chat.", "pt-BR": "Essa viagem não está mais na conversa.", "pt-PT": "Essa viagem já não está na conversa.", pl: "Tej podróży nie ma już w rozmowie." },
  "Pick two to five places.": { es: "Elige de dos a cinco sitios.", "pt-BR": "Escolha de dois a cinco lugares.", "pt-PT": "Escolhe de dois a cinco sítios.", pl: "Wybierz od dwóch do pięciu miejsc." },
  "That one's been decided.": { es: "Eso ya está decidido.", "pt-BR": "Isso já foi decidido.", "pt-PT": "Isso já foi decidido.", pl: "To już rozstrzygnięte." },
  "Whoever asked decides, or anyone once you've all voted.": { es: "Decide quien preguntó, o cualquiera cuando hayáis votado todos.", "pt-BR": "Quem perguntou decide, ou qualquer um depois que todos votarem.", "pt-PT": "Decide quem perguntou, ou qualquer pessoa quando todos tiverem votado.", pl: "Decyduje osoba, która pytała, albo ktokolwiek, gdy wszyscy zagłosują." },
  "Nobody has voted yet.": { es: "Aún no ha votado nadie.", "pt-BR": "Ninguém votou ainda.", "pt-PT": "Ainda ninguém votou.", pl: "Nikt jeszcze nie zagłosował." },
  "It's a tie. Pick one of the two.": { es: "Hay empate. Elige uno de los dos.", "pt-BR": "Deu empate. Escolha um dos dois.", "pt-PT": "Há um empate. Escolhe um dos dois.", pl: "Jest remis. Wybierz jedno z miejsc." },
  "That's as many places as a trip in a chat can take.": { es: "No caben más sitios en un viaje del chat.", "pt-BR": "Não cabem mais lugares em uma viagem na conversa.", "pt-PT": "Não cabem mais sítios numa viagem na conversa.", pl: "Więcej miejsc nie zmieści się w podróży w rozmowie." },
  "Only whoever added it, or whose trip it is, can take it off.": { es: "Solo puede quitarlo quien lo añadió o quien hace el viaje.", "pt-BR": "Só quem adicionou, ou quem criou a viagem, pode tirar.", "pt-PT": "Só quem adicionou, ou quem criou a viagem, pode tirar.", pl: "Usunąć może tylko osoba, która to dodała, albo autor podróży." },
  "Only whoever started the crew can take someone out.": { es: "Solo quien creó la pandilla puede sacar a alguien.", "pt-BR": "Só quem criou a turma pode tirar alguém.", "pt-PT": "Só quem criou o grupo pode tirar alguém.", pl: "Usunąć kogoś z ekipy może tylko jej założyciel." },
  "Crew links aren't open in your country yet. A friend can add you to their crew instead.": { es: "Los enlaces de pandilla aún no están disponibles en tu país. Un amigo puede añadirte a la suya.", "pt-BR": "Os links de turma ainda não estão disponíveis no seu país. Um amigo pode colocar você na turma.", "pt-PT": "Os links de grupo ainda não estão disponíveis no teu país. Um amigo pode pôr-te no grupo.", pl: "Linki do ekip nie działają jeszcze w twoim kraju. Ktoś ze znajomych może cię dodać." },
  // Shared visits and their invites.
  "Save the visit first.": { es: "Primero guarda la visita.", "pt-BR": "Salve a visita primeiro.", "pt-PT": "Guarda a visita primeiro.", pl: "Najpierw zapisz wizytę." },
  "This visit is just for you. Turn off Just me to tag friends.": { es: "Esta visita es solo para ti. Desactiva Solo yo para etiquetar a tus amigos.", "pt-BR": "Esta visita é só para você. Desative Só eu para marcar amigos.", "pt-PT": "Esta visita é só para ti. Desativa Só eu para identificar amigos.", pl: "Ta wizyta jest tylko dla ciebie. Wyłącz Tylko ja, żeby oznaczyć znajomych." },
  "This visit already has the most people it can have.": { es: "Esta visita ya tiene el máximo de personas.", "pt-BR": "Esta visita já tem o máximo de pessoas.", "pt-PT": "Esta visita já tem o máximo de pessoas.", pl: "Ta wizyta ma już maksymalną liczbę osób." },
  "That's a lot of invites for one day. Try again tomorrow.": { es: "Son muchas invitaciones para un día. Prueba otra vez mañana.", "pt-BR": "São muitos convites para um dia. Tente de novo amanhã.", "pt-PT": "São muitos convites para um dia. Tenta de novo amanhã.", pl: "To dużo zaproszeń jak na jeden dzień. Spróbuj ponownie jutro." },
  "Someone's already used this invite. Ask for a new link.": { es: "Alguien ya usó esta invitación. Pide un enlace nuevo.", "pt-BR": "Alguém já usou este convite. Peça um link novo.", "pt-PT": "Alguém já usou este convite. Pede um link novo.", pl: "Ktoś już skorzystał z tego zaproszenia. Poproś o nowy link." },
  // Crews.
  "Give the crew a name and pick some friends.": { es: "Ponle nombre a la pandilla y elige a tus amigos.", "pt-BR": "Dê um nome à turma e escolha seus amigos.", "pt-PT": "Dá um nome ao grupo e escolhe os teus amigos.", pl: "Nazwij ekipę i wybierz znajomych." },
  "Add at least one friend.": { es: "Añade al menos a una persona.", "pt-BR": "Adicione pelo menos uma pessoa.", "pt-PT": "Adiciona pelo menos uma pessoa.", pl: "Dodaj co najmniej jedną osobę." },
  "The crew list is full (300 places).": { es: "La lista de la pandilla está llena (300 sitios).", "pt-BR": "A lista da turma está cheia (300 lugares).", "pt-PT": "A lista do grupo está cheia (300 sítios).", pl: "Lista ekipy jest pełna (300 miejsc)." },
  "Open your profile once, then try again.": { es: "Abre tu perfil una vez y prueba de nuevo.", "pt-BR": "Abra seu perfil uma vez e tente de novo.", "pt-PT": "Abre o teu perfil uma vez e tenta de novo.", pl: "Otwórz raz swój profil i spróbuj ponownie." },
  // Showdown.
  "That's a lot of invites. Try again in a few minutes.": { es: "Son muchas invitaciones. Prueba otra vez en unos minutos.", "pt-BR": "São muitos convites. Tente de novo em alguns minutos.", "pt-PT": "São muitos convites. Tenta de novo daqui a uns minutos.", pl: "To dużo zaproszeń. Spróbuj ponownie za kilka minut." },
  "Join the game first.": { es: "Primero únete a la partida.", "pt-BR": "Entre no jogo primeiro.", "pt-PT": "Entra no jogo primeiro.", pl: "Najpierw dołącz do gry." },
  "You're not in this game. Join with the code first.": { es: "No estás en esta partida. Únete primero con el código.", "pt-BR": "Você não está neste jogo. Entre com o código primeiro.", "pt-PT": "Não estás neste jogo. Entra primeiro com o código.", pl: "Nie ma cię w tej grze. Najpierw dołącz kodem." },
  "Only the host can pick the city.": { es: "Solo quien organiza puede elegir la ciudad.", "pt-BR": "Só quem organiza pode escolher a cidade.", "pt-PT": "Só quem organiza pode escolher a cidade.", pl: "Miasto wybiera tylko gospodarz." },
  "Pick the city before you start.": { es: "Elige la ciudad antes de empezar.", "pt-BR": "Escolha a cidade antes de começar.", "pt-PT": "Escolhe a cidade antes de começar.", pl: "Wybierz miasto, zanim zaczniecie." },
  "Only the host can start.": { es: "Solo quien organiza puede empezar.", "pt-BR": "Só quem organiza pode começar.", "pt-PT": "Só quem organiza pode começar.", pl: "Grę zaczyna tylko gospodarz." },
  "Only the host can start another round.": { es: "Solo quien organiza puede empezar otra ronda.", "pt-BR": "Só quem organiza pode começar outra rodada.", "pt-PT": "Só quem organiza pode começar outra ronda.", pl: "Kolejną rundę zaczyna tylko gospodarz." },
  "The round already started.": { es: "La ronda ya ha empezado.", "pt-BR": "A rodada já começou.", "pt-PT": "A ronda já começou.", pl: "Runda już trwa." },
  "The swipe round is over.": { es: "La ronda de deslizar ha terminado.", "pt-BR": "A rodada de deslizar acabou.", "pt-PT": "A ronda de deslizar acabou.", pl: "Runda przesuwania już się skończyła." },
  "Voting is closed.": { es: "La votación está cerrada.", "pt-BR": "A votação está encerrada.", "pt-PT": "A votação está encerrada.", pl: "Głosowanie jest zamknięte." },
  "That face-off is over.": { es: "Ese duelo ya ha terminado.", "pt-BR": "Esse duelo já acabou.", "pt-PT": "Esse duelo já acabou.", pl: "Ten pojedynek już się skończył." },
  // Phone codes.
  "That's a few codes today. Try again tomorrow; friends can still find you by your friend code.": { es: "Ya van varios códigos hoy. Prueba otra vez mañana; mientras, te pueden encontrar con tu código de amistad.", "pt-BR": "Já foram vários códigos hoje. Tente de novo amanhã; até lá, dá para encontrar você pelo código de amizade.", "pt-PT": "Já foram vários códigos hoje. Tenta de novo amanhã; até lá, podem encontrar-te pelo código de amizade.", pl: "To już kilka kodów dzisiaj. Spróbuj ponownie jutro. Znajomi nadal znajdą cię po kodzie znajomego." },
};

/** Refusals with a number in them. */
const COUNTED: [RegExp, (n: string) => Say][] = [
  [/^You're in (\d+) crews already\. Leave one first\.$/, (n) => ({ es: `Ya estás en ${n} pandillas. Sal de una primero.`, "pt-BR": `Você já está em ${n} turmas. Saia de uma primeiro.`, "pt-PT": `Já estás em ${n} grupos. Sai de um primeiro.`, pl: `Liczba twoich ekip: ${n}, więcej się nie da. Najpierw opuść jedną.` })],
];

export function refusalIn(error: string, l: Lang): string {
  if (l === "en") return error;
  if (Object.hasOwn(REFUSALS, error)) return REFUSALS[error][l];
  for (const [is, say] of COUNTED) {
    const m = error.match(is);
    if (m) return say(m[1])[l];
  }
  return error;
}

/** Puts `error` in a 4xx answer into the phone's language. Everything else in the answer, and every other answer, is left alone. */
export const refusalsInTheirLanguage: RequestHandler = (req, res, next) => {
  const l = langFrom(req.get("accept-language"));
  if (l !== "en") {
    const json = res.json.bind(res);
    res.json = (body?: unknown) => {
      const error = res.statusCode >= 400 && res.statusCode < 500 ? (body as { error?: unknown } | null | undefined)?.error : undefined;
      return json(typeof error === "string" ? { ...(body as object), error: refusalIn(error, l) } : body);
    };
  }
  next();
};
