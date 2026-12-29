import crypto from "node:crypto";
import { env } from "../env.js";

/**
 * Chili Showdown: a quick live game for a group deciding where to eat.
 *
 * Rooms live in memory only (they last minutes, nothing is worth a database row).
 * Flow: lobby (everyone drops in spots) → swipe (30s, everyone swipes the same deck at once)
 * → finals (top 4 go head to head: two semis and a final, 10s each, live votes) → done (winner).
 * Ties are settled by a coin flip on the server so every phone sees the same result.
 *
 * Every signed-in person has their own code ("My code"), the same every time, made from their account id.
 * Opening Showdown opens a lobby on that code; a friend anywhere in the world types it and lands in it.
 */

export const SWIPE_MS = 15_000;   // short on purpose: quick, gut calls
export const MATCH_MS = 10_000;
export const REVEAL_MS = 2_600; // pause between matches so everyone sees who went through
const ROOM_TTL_MS = 2 * 60 * 60 * 1000;
const MAX_ROOMS = 5_000;
export const MAX_PLAYERS = 12;
const MAX_CARDS_PER_PLAYER = 8;
export const MAX_DECK = 12;

export type Phase = "lobby" | "swipe" | "finals" | "done";

export interface Card {
  id: string;
  name: string;
  experience: "restaurant" | "coffee" | "bar";
  cuisine?: string;
  area?: string;
  city?: string;
  country?: string;
  lat: number;
  lng: number;
  /** Who put it in: "hit list" cards carry the player's name, nearby picks carry none. */
  from: string[];
  /** The best verdict (1-5) anyone in the room has given it, if someone has been. */
  rating?: number;
}

/** A city: where a player is right now, or the city a Showdown is for. */
export interface Place {
  name: string;
  country?: string;
  lat?: number;
  lng?: number;
}

export interface Player {
  id: string;
  /** Where this player's phone is right now (city level), if it said. */
  here?: Place;
  /** The account behind this seat, when they're signed in (never sent to phones). */
  userId?: string;
  name: string;
  secret: string;
  joinedAt: number;
  swiped: boolean;
  lastSeen: number;
}

export interface Match {
  a: string;
  b: string;
  votes: Record<string, string>; // playerId → cardId
  winner?: string;
  coinFlip?: boolean;
  startsAt: number;
  endsAt: number;
}

export interface Room {
  code: string;
  /** The city this Showdown is for: the host's city, unless the host picked another one (cityByHost). */
  city?: Place;
  cityByHost?: boolean;
  /** Set when this is someone's own code: the account it belongs to. */
  ownerId?: string;
  version: number;
  phase: Phase;
  hostId: string;
  vibe: string;
  players: Player[];
  /** Cards each player put in during the lobby. */
  offered: Record<string, Card[]>;
  /** Nearby picks the host's phone found for the chosen vibe. */
  nearby: Card[];
  deck: Card[];
  likes: Record<string, string[]>; // playerId → card ids they swiped right on
  tally: Record<string, number>;
  finalists: string[];
  matches: Match[];
  winner?: string;
  swipeEndsAt?: number;
  createdAt: number;
  touchedAt: number;
  timer?: NodeJS.Timeout;
  waiters: Set<() => void>;
}

const rooms = new Map<string, Room>();
/** Personal codes seen since this server started, so a one-off game never takes someone's own code. */
const owned = new Set<string>();

// No lookalikes (0/O, 1/I/L), and no vowels so codes never spell words.
const ALPHABET = "23456789BCDFGHJKMNPQRSTVWXZ";
// Six characters: 387 million codes, so live games can't be found by guessing (four gave about half a million).
export const CODE_LENGTH = 6;

function newCode(): string {
  for (let i = 0; i < 50; i++) {
    const bytes = crypto.randomBytes(CODE_LENGTH);
    const code = Array.from(bytes, (b) => ALPHABET[b % ALPHABET.length]).join("");
    if (!rooms.has(code) && !owned.has(code)) return code;
  }
  throw new ShowdownError(503, "Too many games right now. Try again in a minute.");
}

const token = (n = 12) => crypto.randomBytes(n).toString("base64url");

/** A person's own code: the same six characters every time, from their account id and a server secret. */
export function personalCode(userId: string): string {
  const bytes = crypto.createHmac("sha256", `showdown:${env.jwtSecret}`).update(userId).digest();
  return Array.from(bytes.subarray(0, CODE_LENGTH), (b) => ALPHABET[b % ALPHABET.length]).join("");
}

export class ShowdownError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

function sweep(now = Date.now()) {
  for (const [code, r] of rooms) {
    if (now - r.touchedAt > ROOM_TTL_MS) {
      if (r.timer) clearTimeout(r.timer);
      r.waiters.forEach((w) => w());
      rooms.delete(code);
      roomsDirty = true;
    }
  }
}
setInterval(sweep, 60_000).unref();

/** Set when any room changed since the store last saved (lib/showdownStore.ts). */
export let roomsDirty = false;
export const markSaved = () => { roomsDirty = false; };

/** Every live room as plain data (no timers or waiting requests), for saving across restarts. */
export function snapshotRooms(): Omit<Room, "timer" | "waiters">[] {
  return [...rooms.values()].map(({ timer: _t, waiters: _w, ...rest }) => rest);
}

/**
 * Puts saved rooms back after a restart or deploy, and restarts their clocks: a swipe round ends when it would have,
 * and a face-off in progress ends on time. Rooms older than the TTL are skipped.
 */
export function restoreRooms(saved: Omit<Room, "timer" | "waiters">[], now = Date.now()): number {
  let n = 0;
  for (const s of saved) {
    if (!s?.code || rooms.has(s.code) || now - s.touchedAt > ROOM_TTL_MS) continue;
    const r: Room = { ...s, waiters: new Set() };
    rooms.set(r.code, r);
    if (r.ownerId) owned.add(r.code);
    if (r.phase === "swipe" && r.swipeEndsAt) schedule(r, Math.max(0, r.swipeEndsAt - now) + 400, () => endSwipe(r));
    if (r.phase === "finals") scheduleMatchEnd(r);
    n++;
  }
  return n;
}

function bump(r: Room) {
  roomsDirty = true;
  r.version += 1;
  r.touchedAt = Date.now();
  const waiting = [...r.waiters];
  r.waiters.clear();
  waiting.forEach((w) => w());
}

function clean(s: unknown, max: number): string {
  return String(s ?? "").replace(/[\u0000-\u001f]/g, "").trim().slice(0, max);
}

export function sanitizeCard(c: Partial<Card>): Card | null {
  const lat = Number(c.lat), lng = Number(c.lng);
  const name = clean(c.name, 80);
  const id = clean(c.id, 200);
  const exp = c.experience === "coffee" || c.experience === "bar" ? c.experience : "restaurant";
  if (!name || !id || !Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  const rating = Number(c.rating);
  return {
    id, name, experience: exp, lat, lng,
    cuisine: clean(c.cuisine, 60) || undefined,
    area: clean(c.area, 60) || undefined,
    city: clean(c.city, 60) || undefined,
    country: clean(c.country, 2) || undefined,
    from: [],
    rating: Number.isInteger(rating) && rating >= 1 && rating <= 5 ? rating : undefined,
  };
}

export function sanitizePlace(raw: unknown): Place | undefined {
  if (!raw || typeof raw !== "object") return undefined;
  const o = raw as Record<string, unknown>;
  const name = clean(o.name ?? o.city, 60);
  if (!name) return undefined;
  const lat = Number(o.lat), lng = Number(o.lng);
  const ok = Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180 && !(lat === 0 && lng === 0);
  return { name, country: clean(o.country, 2).toUpperCase() || undefined, ...(ok ? { lat, lng } : {}) };
}

const fold = (s: string) => s.toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, " ").trim();
function km(a: { lat?: number; lng?: number }, b: { lat?: number; lng?: number }): number {
  if (a.lat == null || a.lng == null || b.lat == null || b.lng == null) return Infinity;
  const r = Math.PI / 180, dLat = (b.lat - a.lat) * r, dLng = (b.lng - a.lng) * r;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(dLng / 2) ** 2;
  return 2 * 6371 * Math.asin(Math.sqrt(h));
}
/** Same city: the same name (and country, when both say), or within 60 km (Apple names suburbs and districts differently). */
export function sameCity(a: Place, b: Place): boolean {
  if (km(a, b) <= 60) return true;
  if (a.country && b.country && a.country !== b.country) return false;
  return fold(a.name) === fold(b.name);
}

/**
 * A player's phone says where it is. The host's city becomes the room's city, unless the host picked one on purpose.
 */
export function setHere(r: Room, playerId: string, raw: unknown) {
  const here = sanitizePlace(raw);
  const p = r.players.find((x) => x.id === playerId);
  if (!here || !p) return;
  p.here = here;
  if (p.id === r.hostId && !r.cityByHost) r.city = here;
  bump(r);
}

/** Only the host picks the city ("we're spread out, but this one's for Singapore"), in the lobby. */
export function setCity(code: string, secret: unknown, raw: unknown) {
  const r = getRoom(code);
  const p = player(r, secret);
  if (p.id !== r.hostId) throw new ShowdownError(403, "Only the host can pick the city.");
  if (r.phase !== "lobby") throw new ShowdownError(409, "Pick the city before you start.");
  const city = sanitizePlace(raw);
  if (!city) throw new ShowdownError(400, "Which city?");
  r.city = city;
  r.cityByHost = true;
  // Spots the host's phone found nearby belong to where the host is; they're found again for the new city.
  if (!p.here || !sameCity(p.here, city)) r.nearby = [];
  bump(r);
}

/** Cards in the room's city (or without a place to check): a Showdown for Singapore never deals a Dubai spot. */
export function inRoomCity(r: Room, c: Card): boolean {
  if (!r.city) return true;
  if (r.city.lat != null && r.city.lng != null) return km(r.city, c) <= 60;
  return !c.city || sameCity(r.city, { name: c.city, country: c.country });
}

export function getRoom(code: string): Room {
  const r = rooms.get(code.toUpperCase());
  // Older apps look for "finished" or "wrong" in this message, so both words stay.
  if (!r) throw new ShowdownError(404, "No game on that code right now. It may have finished, or the code is wrong. If it's a friend's code, ask them to open Showdown first.");
  return r;
}

function player(r: Room, secret: unknown): Player {
  const p = r.players.find((x) => x.secret === secret);
  if (!p) throw new ShowdownError(403, "You're not in this game. Join with the code first.");
  p.lastSeen = Date.now();
  tidy(r);
  return p;
}

/** A host whose phone has gone quiet this long (app closed without leaving) hands the game to someone still here. */
export const HOST_QUIET_MS = 45_000;
/** In the lobby or after the winner, a seat nobody's phone has checked on for this long is cleared. */
export const GHOST_MS = 120_000;

/**
 * Nobody waits on a vanished phone: the host role moves to the longest-seated player who's still around (so
 * Start and Play again keep working), and ghosts leave the lobby so "3 at the table" stays true. Mid-round,
 * seats stay (the swipe and vote timers carry the round on without them).
 */
export function tidy(r: Room, now = Date.now()) {
  let changed = false;
  if (r.phase === "lobby" || r.phase === "done") {
    const gone = r.players.filter((p) => now - p.lastSeen > GHOST_MS);
    if (gone.length && gone.length < r.players.length) {
      r.players = r.players.filter((p) => !gone.includes(p));
      for (const g of gone) delete r.offered[g.id];
      changed = true;
    }
  }
  const host = r.players.find((p) => p.id === r.hostId);
  if (!host || now - host.lastSeen > HOST_QUIET_MS) {
    const next = r.players.filter((p) => now - p.lastSeen <= HOST_QUIET_MS).sort((a, b) => a.joinedAt - b.joinedAt)[0];
    if (next && next.id !== r.hostId) {
      r.hostId = next.id;
      changed = true;
    }
  }
  if (changed) bump(r);
}

/** A phone checking on the room (the long poll) counts as still being here. */
export function touch(r: Room, secret: unknown, now = Date.now()) {
  const p = r.players.find((x) => x.secret === secret);
  if (p) p.lastSeen = now;
  tidy(r, now);
}

function seat(r: Room, name: string, userId?: string, fallback = "Friend"): Player {
  const now = Date.now();
  const base = clean(name, 24) || fallback;
  let n = base, i = 2;
  while (r.players.some((p) => p.name.toLowerCase() === n.toLowerCase())) n = `${base} ${i++}`;
  const p: Player = { id: token(6), userId, name: n, secret: token(), joinedAt: now, swiped: false, lastSeen: now };
  r.players.push(p);
  return p;
}

export function createRoom(name: string, vibe: string, opts: { code?: string; ownerId?: string; userId?: string } = {}) {
  sweep();
  if (rooms.size >= MAX_ROOMS) throw new ShowdownError(503, "Too many games right now. Try again in a minute.");
  const now = Date.now();
  const r: Room = {
    code: opts.code ?? newCode(), ownerId: opts.ownerId, version: 1, phase: "lobby", hostId: "", vibe: clean(vibe, 40) || "Anything",
    players: [], offered: {}, nearby: [], deck: [], likes: {}, tally: {}, finalists: [], matches: [],
    createdAt: now, touchedAt: now, waiters: new Set(),
  };
  const host = seat(r, name, opts.userId, "Host");
  r.hostId = host.id;
  rooms.set(r.code, r);
  return { room: r, me: host };
}

/**
 * Opens the lobby on someone's own code, or puts them back in it. They always host their own code.
 * Falls back to a one-off code when their room is mid-round without them, or (very rarely) when another
 * account's code came out the same and that person is playing right now.
 */
export function openMine(userId: string, name: string, vibe: string, secret?: unknown) {
  const code = personalCode(userId);
  owned.add(code);
  const r = rooms.get(code);
  if (!r) return createRoom(name, vibe, { code, ownerId: userId, userId });
  if (r.ownerId !== userId) return createRoom(name, vibe, { userId });
  const back = typeof secret === "string" && secret ? r.players.find((p) => p.secret === secret) : undefined;
  if (r.phase === "swipe" || r.phase === "finals") {
    if (back) return { room: r, me: back };
    return createRoom(name, vibe, { userId });
  }
  if (r.phase === "done") {
    if (r.timer) clearTimeout(r.timer);
    r.phase = "lobby";
    r.deck = []; r.likes = {}; r.tally = {}; r.finalists = []; r.matches = []; r.winner = undefined; r.swipeEndsAt = undefined;
    r.players.forEach((x) => (x.swiped = false));
  }
  let me = back;
  if (!me) {
    // An earlier visit that never said goodbye (the app was closed): clear that seat so they don't show twice.
    for (const old of r.players.filter((p) => p.userId === userId)) delete r.offered[old.id];
    r.players = r.players.filter((p) => p.userId !== userId);
    me = seat(r, name, userId, "Host");
  }
  me.lastSeen = Date.now();
  r.hostId = me.id;
  bump(r);
  return { room: r, me };
}

export function joinRoom(code: string, name: string, userId?: string) {
  const r = getRoom(code);
  if (r.players.length >= MAX_PLAYERS) throw new ShowdownError(409, "This game is full.");
  if (r.phase !== "lobby") throw new ShowdownError(409, "This round already started. Ask them to start another.");
  const p = seat(r, name, userId);
  bump(r);
  return { room: r, me: p };
}

export function leaveRoom(code: string, secret: unknown) {
  const r = getRoom(code);
  const p = player(r, secret);
  r.players = r.players.filter((x) => x.id !== p.id);
  delete r.offered[p.id];
  if (r.players.length === 0) {
    if (r.timer) clearTimeout(r.timer);
    rooms.delete(r.code);
    roomsDirty = true;
    bump(r);
    return;
  }
  if (r.hostId === p.id) r.hostId = r.players[0].id;
  if (r.phase === "swipe" && r.players.every((x) => x.swiped)) endSwipe(r);
  bump(r);
}

export function offerCards(code: string, secret: unknown, cards: Partial<Card>[], nearby?: Partial<Card>[], vibe?: string) {
  const r = getRoom(code);
  const p = player(r, secret);
  if (r.phase !== "lobby") throw new ShowdownError(409, "The round already started.");
  r.offered[p.id] = (cards ?? []).slice(0, MAX_CARDS_PER_PLAYER).map(sanitizeCard).filter((c): c is Card => !!c)
    .map((c) => ({ ...c, from: [p.name] }));
  if (p.id === r.hostId) {
    if (nearby) r.nearby = nearby.slice(0, MAX_DECK).map(sanitizeCard).filter((c): c is Card => !!c);
    if (vibe) r.vibe = clean(vibe, 40) || r.vibe;
  }
  bump(r);
}

function shuffle<T>(a: T[]): T[] {
  const out = [...a];
  for (let i = out.length - 1; i > 0; i--) {
    const j = crypto.randomInt(i + 1);
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}

/** Everyone's hit-list picks first (merged when two people saved the same spot), topped up with nearby picks. */
export function buildDeck(r: Room): Card[] {
  const byId = new Map<string, Card>();
  for (const p of r.players) {
    for (const c of (r.offered[p.id] ?? []).filter((x) => inRoomCity(r, x))) {
      const have = byId.get(c.id);
      if (have) {
        have.from = [...new Set([...have.from, ...c.from])];
        have.rating = Math.max(have.rating ?? 0, c.rating ?? 0) || undefined;
      } else byId.set(c.id, { ...c, from: [...c.from] });
    }
  }
  // Spots more people want go in first if we have to trim.
  let picks = shuffle([...byId.values()]).sort((a, b) => b.from.length - a.from.length).slice(0, MAX_DECK - 2);
  for (const c of shuffle(r.nearby.filter((x) => inRoomCity(r, x)))) {
    if (picks.length >= MAX_DECK) break;
    if (!picks.some((x) => x.id === c.id)) picks.push({ ...c, from: [] });
  }
  return shuffle(picks);
}

export function startRoom(code: string, secret: unknown) {
  const r = getRoom(code);
  const p = player(r, secret);
  if (p.id !== r.hostId) throw new ShowdownError(403, "Only the host can start.");
  if (r.phase !== "lobby") throw new ShowdownError(409, "Already started.");
  const deck = buildDeck(r);
  if (deck.length < 2) throw new ShowdownError(409, r.city ? `Need at least two spots in ${r.city.name} to play. Add some from your hit list or pick a vibe.` : "Need at least two spots to play. Add some from your hit list or pick a vibe.");
  r.deck = deck;
  r.likes = {};
  r.tally = {};
  r.finalists = [];
  r.matches = [];
  r.winner = undefined;
  r.players.forEach((x) => (x.swiped = false));
  r.phase = "swipe";
  r.swipeEndsAt = Date.now() + SWIPE_MS;
  schedule(r, SWIPE_MS + 400, () => endSwipe(r));
  bump(r);
}

function schedule(r: Room, ms: number, fn: () => void) {
  if (r.timer) clearTimeout(r.timer);
  r.timer = setTimeout(() => {
    r.timer = undefined;
    if (rooms.get(r.code) === r) fn();
  }, ms);
  r.timer.unref?.();
}

export function submitSwipes(code: string, secret: unknown, likes: unknown) {
  const r = getRoom(code);
  const p = player(r, secret);
  if (r.phase !== "swipe") throw new ShowdownError(409, "The swipe round is over.");
  const ids = new Set(r.deck.map((c) => c.id));
  r.likes[p.id] = [...new Set(Array.isArray(likes) ? likes.map(String) : [])].filter((id) => ids.has(id));
  p.swiped = true;
  if (r.players.every((x) => x.swiped)) endSwipe(r);
  else bump(r);
}

function endSwipe(r: Room) {
  if (r.phase !== "swipe") return;
  const tally: Record<string, number> = Object.fromEntries(r.deck.map((c) => [c.id, 0]));
  for (const ids of Object.values(r.likes)) for (const id of ids) if (id in tally) tally[id] += 1;
  r.tally = tally;
  // Top 4 by likes; ties broken at random so it's fair.
  const order = shuffle(r.deck.map((c) => c.id)).sort((a, b) => tally[b] - tally[a]);
  const n = order.length >= 4 ? 4 : 2;
  r.finalists = order.slice(0, n);
  r.phase = "finals";
  const now = Date.now() + REVEAL_MS; // a beat to show the leaderboard before the first face-off
  if (n === 4) {
    const [s1, s2, s3, s4] = r.finalists;
    r.matches = [match(s1, s4, now), match(s2, s3, now + MATCH_MS + REVEAL_MS)];
  } else {
    r.matches = [match(r.finalists[0], r.finalists[1], now)];
  }
  scheduleMatchEnd(r);
  bump(r);
}

function match(a: string, b: string, startsAt: number): Match {
  return { a, b, votes: {}, startsAt, endsAt: startsAt + MATCH_MS };
}

function current(r: Room): Match | undefined {
  return r.matches.find((m) => !m.winner);
}

function scheduleMatchEnd(r: Room) {
  const m = current(r);
  if (!m) return;
  schedule(r, Math.max(0, m.endsAt - Date.now()) + 300, () => endMatch(r));
}

export function vote(code: string, secret: unknown, matchIndex: number, pick: unknown) {
  const r = getRoom(code);
  const p = player(r, secret);
  if (r.phase !== "finals") throw new ShowdownError(409, "Voting is closed.");
  const m = r.matches[matchIndex];
  if (!m || m.winner || m !== current(r)) throw new ShowdownError(409, "That face-off is over.");
  if (Date.now() < m.startsAt - 500) throw new ShowdownError(409, "Hold on, it hasn't started.");
  if (pick !== m.a && pick !== m.b) throw new ShowdownError(400, "Pick one of the two.");
  m.votes[p.id] = pick;
  if (r.players.every((x) => m.votes[x.id])) {
    // Everyone's in: end it now rather than waiting out the clock.
    m.endsAt = Math.min(m.endsAt, Date.now() + 600);
    scheduleMatchEnd(r);
  }
  bump(r);
}

function endMatch(r: Room) {
  const m = current(r);
  if (!m || r.phase !== "finals") return;
  const votes = Object.values(m.votes);
  const a = votes.filter((v) => v === m.a).length, b = votes.filter((v) => v === m.b).length;
  if (a === b) {
    m.coinFlip = true;
    m.winner = crypto.randomInt(2) === 0 ? m.a : m.b;
  } else m.winner = a > b ? m.a : m.b;
  m.endsAt = Math.min(m.endsAt, Date.now());

  const done = r.matches.filter((x) => x.winner);
  if (r.finalists.length === 4 && r.matches.length === 2 && done.length === 2) {
    // Semis are over: the final starts after a beat.
    const start = Date.now() + REVEAL_MS;
    r.matches.push(match(r.matches[0].winner!, r.matches[1].winner!, start));
  } else if (!current(r)) {
    r.winner = m.winner;
    r.phase = "done";
    bump(r);
    return;
  }
  // The next face-off starts a beat after this one ends, whatever its planned time was.
  const next = current(r)!;
  const start = Math.max(Date.now() + REVEAL_MS, Math.min(next.startsAt, Date.now() + REVEAL_MS));
  next.startsAt = start;
  next.endsAt = start + MATCH_MS;
  scheduleMatchEnd(r);
  bump(r);
}

export function playAgain(code: string, secret: unknown) {
  const r = getRoom(code);
  const p = player(r, secret);
  if (p.id !== r.hostId) throw new ShowdownError(403, "Only the host can start another round.");
  if (r.timer) clearTimeout(r.timer);
  r.phase = "lobby";
  r.deck = []; r.likes = {}; r.tally = {}; r.finalists = []; r.matches = []; r.winner = undefined; r.swipeEndsAt = undefined;
  r.players.forEach((x) => (x.swiped = false));
  bump(r);
}

/** What phones see. Never includes secrets, and never shows how others swiped until the round ends. */
export function publicRoom(r: Room, meId?: string) {
  const offeredCount = Object.fromEntries(r.players.map((p) => [p.id, (r.offered[p.id] ?? []).length]));
  return {
    code: r.code,
    version: r.version,
    phase: r.phase,
    hostId: r.hostId,
    vibe: r.vibe,
    serverNow: Date.now(),
    // city: what this Showdown is for. Each player's own city, and away = they're somewhere else (the app asks
    // "Not everyone's in Singapore. Play for Singapore anyway?"; only the host can change the city).
    city: r.city ? { name: r.city.name, country: r.city.country ?? null } : null,
    cityByHost: !!r.cityByHost,
    players: r.players.map((p) => ({
      id: p.id, name: p.name, swiped: p.swiped, offered: offeredCount[p.id] ?? 0,
      city: p.here?.name ?? null, away: !!(r.city && p.here && !sameCity(p.here, r.city)),
    })),
    allHere: r.players.every((p) => !r.city || !p.here || sameCity(p.here, r.city)),
    nearbyCount: r.nearby.length,
    deck: r.phase === "lobby" ? [] : r.deck,
    swipeEndsAt: r.swipeEndsAt ?? null,
    tally: r.phase === "finals" || r.phase === "done" ? r.tally : {},
    finalists: r.finalists,
    matches: r.matches.map((m) => ({
      a: m.a, b: m.b, startsAt: m.startsAt, endsAt: m.endsAt, winner: m.winner ?? null, coinFlip: !!m.coinFlip,
      votesA: Object.values(m.votes).filter((v) => v === m.a).length,
      votesB: Object.values(m.votes).filter((v) => v === m.b).length,
      voters: Object.keys(m.votes),
      myVote: meId ? m.votes[meId] ?? null : null,
    })),
    winner: r.winner ?? null,
  };
}

/** Resolves when the room changes or after `ms`, whichever comes first. */
export function waitForChange(r: Room, since: number, ms: number): Promise<void> {
  if (r.version !== since) return Promise.resolve();
  return new Promise((resolve) => {
    const done = () => { clearTimeout(t); r.waiters.delete(done); resolve(); };
    const t = setTimeout(done, ms);
    r.waiters.add(done);
  });
}

export function secretToId(r: Room, secret: unknown): string | undefined {
  return r.players.find((p) => p.secret === secret)?.id;
}

/** For tests. */
export function _reset() {
  for (const r of rooms.values()) if (r.timer) clearTimeout(r.timer);
  rooms.clear();
}
