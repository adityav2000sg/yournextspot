import assert from "node:assert/strict";
import test from "node:test";
import express from "express";
import { showdownRouter } from "../server/src/routes/showdown.ts";
import { _reset } from "../server/src/lib/showdown.ts";

const card = (id: string, name = id) => ({ id, name, experience: "restaurant", lat: 1.3, lng: 103.8 });

test("a full Showdown: lobby, swipe, semis, final, winner", async (t) => {
  _reset();
  const app = express();
  app.use(express.json());
  app.use("/s", showdownRouter);
  const server = app.listen(0);
  t.after(() => { server.close(); _reset(); });
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/s`;
  const post = async (path: string, body: object, secret?: string) => {
    const r = await fetch(base + path, { method: "POST", headers: { "content-type": "application/json", ...(secret ? { "x-showdown-secret": secret } : {}) }, body: JSON.stringify(body) });
    return { status: r.status, json: await r.json() as any };
  };

  const host = await post("/", { name: "Aditya", vibe: "Spicy" });
  assert.equal(host.status, 200);
  const code = host.json.room.code;
  assert.match(code, /^[2-9A-Z]{6}$/);
  const guest = await post(`/${code}/join`, { name: "Aditya" });
  assert.equal(guest.json.room.players.length, 2);
  assert.equal(guest.json.room.players[1].name, "Aditya 2");
  const H = host.json.me.secret, G = guest.json.me.secret;

  assert.equal((await post(`/${code}/start`, {}, G)).status, 403, "only host starts");
  assert.equal((await post(`/${code}/start`, {}, H)).status, 409, "needs cards");

  await post(`/${code}/cards`, { cards: [card("a"), card("b")], nearby: [card("n1"), card("n2"), card("n3")] }, H);
  await post(`/${code}/cards`, { cards: [card("a"), card("c")] }, G);
  const started = await post(`/${code}/start`, {}, H);
  assert.equal(started.json.room.phase, "swipe");
  assert.equal(started.json.room.deck.length, 6);
  assert.deepEqual(started.json.room.deck.find((c: any) => c.id === "a").from.sort(), ["Aditya", "Aditya 2"]);
  assert.deepEqual(started.json.room.tally, {}, "tally hidden during swipes");

  await post(`/${code}/swipes`, { likes: ["a", "b", "zzz"] }, H);
  const afterSwipe = await post(`/${code}/swipes`, { likes: ["a", "c"] }, G);
  const room = afterSwipe.json.room;
  assert.equal(room.phase, "finals");
  assert.equal(room.tally.a, 2);
  assert.equal(room.finalists[0], "a");
  assert.equal(room.finalists.length, 4);
  assert.equal(room.matches.length, 2);

  // Long-poll returns straight away when the version is stale.
  const polled = await (await fetch(`${base}/${code}?v=0`)).json() as any;
  assert.equal(polled.room.code, code);
  assert.equal(polled.room.players[0].secret, undefined, "secrets never leak");

  // Play the three face-offs: everyone votes, so each ends early.
  const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
  let r = room;
  for (let i = 0; i < 3; i++) {
    const m = r.matches[i];
    await sleep(Math.max(0, m.startsAt - Date.now()) + 50);
    await post(`/${code}/vote`, { match: i, pick: m.a }, H);
    const v = await post(`/${code}/vote`, { match: i, pick: m.b }, G);
    assert.equal(v.json.room.matches[i].votesA + v.json.room.matches[i].votesB, 2);
    await sleep(1100);
    r = (await (await fetch(`${base}/${code}`)).json() as any).room;
    assert.ok(r.matches[i].winner, `match ${i} decided`);
    assert.equal(r.matches[i].coinFlip, true, "one vote each is a coin flip");
  }
  assert.equal(r.phase, "done");
  assert.ok(r.winner);
  assert.equal(r.winner, r.matches[2].winner);
  const again = await post(`/${code}/again`, {}, H);
  assert.equal(again.json.room.phase, "lobby");
});

test("guessing codes is cut off after 30 wrong ones a minute", async (t) => {
  _reset();
  const app = express();
  app.use(express.json());
  app.use("/s", showdownRouter);
  const server = app.listen(0);
  t.after(() => { server.close(); _reset(); });
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/s`;
  const statuses: number[] = [];
  for (let i = 0; i < 30; i++) statuses.push((await fetch(`${base}/ZZZZZ${i % 10}`)).status);
  assert.ok(statuses.every((s) => s === 404));
  assert.equal((await fetch(`${base}/ZZZZZZ`)).status, 429);
  const join = await fetch(`${base}/ZZZZZZ/join`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ name: "Guess" }) });
  assert.equal(join.status, 429, "joining shares the same allowance");
});

test("My code: the same code every time, hosted by its owner, joinable from anywhere", async () => {
  const { openMine, personalCode, joinRoom, leaveRoom, getRoom, _reset: reset } = await import("../server/src/lib/showdown.ts");
  reset();
  const code = personalCode("user-aditya");
  assert.match(code, /^[2-9BCDFGHJKMNPQRSTVWXZ]{6}$/);
  assert.equal(personalCode("user-aditya"), code, "stable");
  assert.notEqual(personalCode("user-anousha"), code);

  // Nobody's playing on it yet: a friend gets the friendly 404 (older apps look for "finished"/"wrong").
  assert.throws(() => joinRoom(code, "Anousha"), (e: any) => e.status === 404 && /finished/.test(e.message) && /wrong/.test(e.message));

  const mine = openMine("user-aditya", "Aditya", "Anything");
  assert.equal(mine.room.code, code);
  assert.equal(mine.room.hostId, mine.me.id);

  // A friend types it in, wherever they are.
  const friend = joinRoom(code, "Anousha", "user-anousha");
  assert.equal(getRoom(code).players.length, 2);

  // Reopening with the same secret keeps the seat; reopening without it (app was closed) replaces the old seat.
  assert.equal(openMine("user-aditya", "Aditya", "Anything", mine.me.secret).me.id, mine.me.id);
  const again = openMine("user-aditya", "Aditya", "Anything");
  assert.notEqual(again.me.id, mine.me.id);
  assert.equal(getRoom(code).players.filter((p) => p.name.startsWith("Aditya")).length, 1, "no ghost seat");
  assert.equal(getRoom(code).hostId, again.me.id, "owner hosts their own code");

  // The owner steps out: the friend keeps the room; the owner comes back as host.
  leaveRoom(code, again.me.secret);
  assert.equal(getRoom(code).hostId, friend.me.id);
  const back = openMine("user-aditya", "Aditya", "Anything");
  assert.equal(getRoom(code).hostId, back.me.id);

  // Someone else's code never hands them this room.
  const other = openMine("user-anousha", "Anousha", "Anything");
  assert.notEqual(other.room.code, code);
  reset();
});
