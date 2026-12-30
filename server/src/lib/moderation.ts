import type { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { canEmailAnyone, env } from "../env.js";
import { deliverPlain } from "./email.js";
import { isRealEmail } from "./placeholderEmail.js";
import { pushToUser } from "./push.js";
import { asLang, type Lang } from "./pushText.js";

/**
 * What a ban stops, how long a report is kept, and what somebody is told when something of theirs is taken down.
 */

/** Said to a banned account that tries to reach other people. Its translations are in refusalText.ts. */
export const CUT_OFF = {
  error: "Your account can't share with other people on Chili. Your own places are still yours. Write to Chili support if you think this is a mistake.",
  code: "banned",
};

/**
 * What a banned account may still change: its own diary, its own settings, leaving things, and anything to do with
 * safety. Everything else that isn't a read is refused, so a new route is shut to them until it's added here.
 * Whoever is banned is out of sight of everyone (lib/social.ts), so a visit saved here is seen by them alone.
 */
const STILL_THEIRS = [
  /^me(\/|$)/, /^auth\//,                                  // settings, signing out, deleting the account (with DELETE)
  /^visits\/[^/]+$/, /^visits\/[^/]+\/photos$/, /^photos\/[^/]+\/done$/, /^rankings$/, /^calendar\//,
  /^lists\/[^/]+$/, /^lists\/by-id\/[^/]+\/leave$/, /^crews\/[^/]+\/leave$/, /^chats\/crews\/[^/]+\/leave$/, /^outings\/[^/]+\/decline$/,
  /^friends\/[^/]+\/mute$/, /^blocks\//, /^reports$/, /^activity\/seen$/,
  /^recs\//, /^ask\//, /^critics$/, /^receipt\/read$/, /^place-photo\//, /^links\/read$/, /^links\/place\/find$/, /^pro\/seen$/, /^shared$/, /^instagram\//,
];

/** True when a banned account may make this request. `url` is the whole path, "/api/native/visits/abc?x=1". */
export function bannedMay(method: string, url: string): boolean {
  if (method === "GET" || method === "HEAD" || method === "OPTIONS") return true;
  const path = url.split("?")[0].replace(/^\/+(api\/)?/, "");
  // Taking away something of your own never reaches anybody. A crew's list and link belong to the whole crew.
  if (method === "DELETE") return !path.startsWith("native/crews/");
  return path.startsWith("native/") && STILL_THEIRS.some((r) => r.test(path.slice("native/".length)));
}

/**
 * For a visit query over other people's visits. A reported post is hidden from everyone but its owner as soon as one
 * person reports it, until an editor has looked. Once an editor has said it's fine it stays up, so reporting it over and
 * over can't keep it down. A report about a comment on it doesn't count.
 */
export const NOT_REPORTED = {
  // Kept for the police: hidden, whatever was said about it before.
  AND: [{ reports: { none: { status: "held", commentId: null, messageId: null } } }, { OR: [
    { reports: { none: { status: "open", commentId: null, messageId: null } } },
    { reports: { some: { status: "dismissed", commentId: null, messageId: null } } },
  ] }],
} satisfies Prisma.VisitEntryWhereInput;

/** A report that's been dealt with is kept this long, for an appeal and to notice someone doing it again. */
export const REPORT_KEEP_DAYS = 365;

/** Old, finished reports go. One that's still open stays until somebody has looked at it. */
export async function pruneReports(now = new Date()): Promise<number> {
  const before = new Date(now.getTime() - REPORT_KEEP_DAYS * 86_400_000);
  await prisma.notice.deleteMany({ where: { createdAt: { lt: before } } });
  return (await prisma.contentReport.deleteMany({ where: { status: { notIn: ["open", "held"] }, updatedAt: { lt: before } } })).count;
}

/**
 * Whoever made these reports is deleting their account. What was reported stays; who said so goes (the database clears
 * reporterId), and so does what they wrote about it, unless nobody has looked at the report yet.
 */
export async function forgetReporter(userId: string) {
  // Raw, so that updatedAt stays the day it was dealt with: that's what the year is counted from.
  await prisma.$executeRaw`UPDATE "ContentReport" SET "details" = NULL WHERE "reporterId" = ${userId} AND "status" <> 'open'`;
}
/** The same, for a report finished after its reporter had gone. */
export async function forgetGoneReporters() {
  await prisma.$executeRaw`UPDATE "ContentReport" SET "details" = NULL WHERE "reporterId" IS NULL AND "status" <> 'open' AND "details" IS NOT NULL`;
}

// ---------- Telling them ----------

export type Removed = { kind: "visit" | "comment" | "message" | "crew"; name: string } | { kind: "ban" };

const clip = (s: string) => (s.length > 200 ? `${s.slice(0, 197)}...` : s);

/**
 * Plain words, in their language: what went, why, and how to ask for another look. Never who reported it.
 * `write`: the address to write to, for the notice inside the app. Without it, it's an email they can answer.
 */
export function removalEmail(r: Removed, lang: Lang, write?: string): { subject: string; text: string } {
  const again: Record<Lang, string> = write ? {
    en: `If you think we got this wrong, write to ${write} and tell us why. A person will look at it again and write back.`,
    es: `Si crees que nos hemos equivocado, escribe a ${write} y cuéntanos por qué. Una persona lo revisará de nuevo y te contestará.`,
    "pt-BR": `Se você acha que erramos, escreva para ${write} e conte por quê. Uma pessoa vai olhar de novo e responder.`,
    "pt-PT": `Se achas que nos enganámos, escreve para ${write} e diz-nos porquê. Uma pessoa vai ver outra vez e responder.`,
    pl: `Jeśli uważasz, że to pomyłka, napisz na ${write} i wyjaśnij dlaczego. Ktoś z nas sprawdzi to jeszcze raz i odpisze.`,
  } : {
    en: "If you think we got this wrong, reply to this email and tell us why. A person will look at it again and write back.",
    es: "Si crees que nos hemos equivocado, responde a este correo y cuéntanos por qué. Una persona lo revisará de nuevo y te contestará.",
    "pt-BR": "Se você acha que erramos, responda a este e-mail e conte por quê. Uma pessoa vai olhar de novo e responder.",
    "pt-PT": "Se achas que nos enganámos, responde a este email e diz-nos porquê. Uma pessoa vai ver outra vez e responder.",
    pl: "Jeśli uważasz, że to pomyłka, odpowiedz na tego maila i napisz dlaczego. Ktoś z nas sprawdzi to jeszcze raz i odpisze.",
  };
  if (r.kind === "ban") {
    const say: Record<Lang, [string, string]> = {
      en: ["Your Chili account can't share with others any more", "Somebody reported your account, and we found it broke Chili's rules. Other people can't see you on Chili now, and you can't write to them or share with them.\n\nYour own places are still yours. You can keep logging, download everything, or delete your account."],
      es: ["Tu cuenta de Chili ya no puede compartir con los demás", "Alguien denunció tu cuenta y vimos que no cumplía las normas de Chili. Ahora nadie te ve en Chili, y no puedes escribir ni compartir nada con otras personas.\n\nTus sitios siguen siendo tuyos. Puedes seguir apuntando, descargarlo todo o eliminar tu cuenta."],
      "pt-BR": ["Sua conta do Chili não pode mais compartilhar com outras pessoas", "Alguém denunciou sua conta, e vimos que ela não seguiu as regras do Chili. Agora ninguém vê você no Chili, e você não pode escrever nem compartilhar com outras pessoas.\n\nSeus lugares continuam sendo seus. Você pode continuar registrando, baixar tudo ou excluir sua conta."],
      "pt-PT": ["A tua conta do Chili já não pode partilhar com outras pessoas", "Alguém denunciou a tua conta, e vimos que não cumpriu as regras do Chili. Agora ninguém te vê no Chili, e não podes escrever nem partilhar com outras pessoas.\n\nOs teus sítios continuam a ser teus. Podes continuar a registar, transferir tudo ou eliminar a tua conta."],
      pl: ["Twoje konto Chili nie może już niczego udostępniać", "Ktoś zgłosił to konto i okazało się, że łamie ono zasady Chili. Inni nie widzą cię teraz w Chili, a ty nie możesz do nich pisać ani niczego im udostępniać.\n\nTwoje miejsca nadal są twoje. Możesz dalej je zapisywać, pobrać wszystko albo usunąć konto."],
    };
    return { subject: say[lang][0], text: `${say[lang][1]}\n\n${again[lang]}` };
  }
  const what = clip(r.name);
  const say: Record<Lang, [string, string]> = {
    en: [r.kind === "crew" ? "We took a crew you were in down on Chili" : "We took something of yours down on Chili", { visit: `We removed your visit to ${what}.`, comment: `We removed your comment: "${what}"`, message: `We removed your message: "${what}"`, crew: `We removed the crew "${what}" and its chat.` }[r.kind] + " Somebody reported it, and we found it broke Chili's rules."],
    es: [r.kind === "crew" ? "Hemos retirado una pandilla en la que estabas" : "Hemos retirado algo tuyo en Chili", { visit: `Hemos retirado tu visita a ${what}.`, comment: `Hemos retirado tu comentario: "${what}"`, message: `Hemos retirado tu mensaje: "${what}"`, crew: `Hemos retirado la pandilla "${what}" y su chat.` }[r.kind] + " Alguien lo denunció y vimos que no cumplía las normas de Chili."],
    "pt-BR": [r.kind === "crew" ? "Removemos uma turma em que você estava" : "Removemos algo seu no Chili", { visit: `Removemos sua visita a ${what}.`, comment: `Removemos seu comentário: "${what}"`, message: `Removemos sua mensagem: "${what}"`, crew: `Removemos a turma "${what}" e a conversa dela.` }[r.kind] + " Alguém denunciou, e vimos que não seguia as regras do Chili."],
    "pt-PT": [r.kind === "crew" ? "Removemos um grupo em que estavas" : "Removemos algo teu no Chili", { visit: `Removemos a tua visita a ${what}.`, comment: `Removemos o teu comentário: "${what}"`, message: `Removemos a tua mensagem: "${what}"`, crew: `Removemos o grupo "${what}" e a conversa dele.` }[r.kind] + " Alguém denunciou, e vimos que não cumpria as regras do Chili."],
    pl: [r.kind === "crew" ? "Usunęliśmy ekipę, do której należysz" : "Usunęliśmy coś twojego z Chili", { visit: `Usunęliśmy twoją wizytę: ${what}.`, comment: `Usunęliśmy twój komentarz: "${what}"`, message: `Usunęliśmy twoją wiadomość: "${what}"`, crew: `Usunęliśmy ekipę „${what}” i jej czat.` }[r.kind] + " Ktoś to zgłosił i okazało się, że łamie to zasady Chili."],
  };
  return { subject: say[lang][0], text: `${say[lang][1]}\n\n${again[lang]}` };
}

/** On the lock screen: why, but not what they wrote. Makes sense on an older Chili too, which can't show the notice. */
const WHY: Record<Lang, string> = {
  en: "Somebody reported it, and we found it broke Chili's rules.", es: "Hubo una denuncia y vimos que no cumplía las normas de Chili.",
  "pt-BR": "Houve uma denúncia, e vimos que não seguia as regras do Chili.", "pt-PT": "Houve uma denúncia, e vimos que não cumpria as regras do Chili.",
  pl: "Było zgłoszenie i okazało się, że to łamie zasady Chili.",
};

/**
 * Tells whoever it was: a notice the app shows when it opens (1.3.6 and newer), a push that says to look, and an email
 * once Chili has a domain to send from. True when it's waiting for them. Never throws: what was taken down stays down.
 */
export async function tellThem(userId: string | null | undefined, r: Removed): Promise<boolean> {
  if (!userId) return false;
  try {
    const u = await prisma.user.findUnique({
      where: { id: userId },
      select: { email: true, pushTokens: { where: { locale: { not: null } }, orderBy: { updatedAt: "desc" }, take: 1, select: { locale: true } } },
    });
    if (!u) return false;
    const lang = asLang(u.pushTokens[0]?.locale);
    const said = removalEmail(r, lang, env.supportEmail || "@chili.app (Instagram)");
    const notice = await prisma.notice.create({ data: { userId, title: said.subject, text: said.text } });
    void pushToUser(userId, (l) => ({ title: removalEmail(r, l).subject, body: WHY[l] }), { thread: "chili", kind: "notice", collapseId: `notice-${notice.id}`, anyPhone: true })
      .catch((e) => console.warn("Notice push failed:", (e as Error).message));
    if (canEmailAnyone && env.supportEmail && isRealEmail(u.email)) {
      const { subject, text } = removalEmail(r, lang);
      await deliverPlain(u.email, subject, text, env.supportEmail).catch((e) => console.error("removal email", (e as Error).message));
    }
    return true;
  } catch (e) {
    console.error("removal notice", (e as Error).message);
    return false;
  }
}

const BACK: Record<Lang, [string, (what: string) => string]> = {
  en: ["We put something of yours back on Chili", (w) => `We looked again at "${w}" and got it wrong the first time, so it's back. Any likes and comments on it couldn't be saved. Sorry about that.`],
  es: ["Hemos devuelto algo tuyo a Chili", (w) => `Hemos vuelto a mirar "${w}" y la primera vez nos equivocamos, así que ya está de vuelta. No pudimos recuperar los me gusta ni los comentarios. Lo sentimos.`],
  "pt-BR": ["Colocamos algo seu de volta no Chili", (w) => `Olhamos de novo para "${w}" e vimos que erramos da primeira vez, então já está de volta. Não deu para recuperar as curtidas nem os comentários. Desculpe.`],
  "pt-PT": ["Voltámos a pôr algo teu no Chili", (w) => `Voltámos a ver "${w}" e percebemos que nos enganámos da primeira vez, por isso já está de volta. Não foi possível recuperar os gostos nem os comentários. Desculpa.`],
  pl: ["Przywróciliśmy coś twojego w Chili", (w) => `Sprawdziliśmy jeszcze raz „${w}” i za pierwszym razem się pomyliliśmy, więc to już wróciło. Polubień i komentarzy nie udało się odzyskać. Przepraszamy.`],
};
/** Something taken down is back. A notice in the app and a push. Never throws. */
export async function tellBack(userId: string | null, name: string): Promise<void> {
  if (!userId) return;
  try {
    const u = await prisma.user.findUnique({ where: { id: userId }, select: { pushTokens: { where: { locale: { not: null } }, orderBy: { updatedAt: "desc" }, take: 1, select: { locale: true } } } });
    if (!u) return;
    const [title, text] = BACK[asLang(u.pushTokens[0]?.locale)];
    const notice = await prisma.notice.create({ data: { userId, title, text: text(clip(name)) } });
    void pushToUser(userId, (l) => ({ title: BACK[l][0], body: BACK[l][1](clip(name)) }), { thread: "chili", kind: "notice", collapseId: `notice-${notice.id}`, anyPhone: true })
      .catch((e) => console.warn("Notice push failed:", (e as Error).message));
  } catch (e) { console.error("put back notice", (e as Error).message); }
}

/** What's waiting to be read, oldest first. */
export const noticesFor = (userId: string) =>
  prisma.notice.findMany({ where: { userId, seenAt: null }, orderBy: { createdAt: "asc" }, take: 5, select: { id: true, title: true, text: true } });
