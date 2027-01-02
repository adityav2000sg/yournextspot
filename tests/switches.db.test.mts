import assert from "node:assert/strict";
import test, { after } from "node:test";

// The switches page and what the apps are told. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
const EDITOR = "editor-switches@example.com";
process.env.ADMIN_EMAILS = [process.env.ADMIN_EMAILS, EDITOR].filter(Boolean).join(",");

const { env } = await import("../server/src/env.ts");
const before = structuredClone(env);
const { prisma } = await import("../server/src/prisma.ts");
const { change, loadSwitches, lastChanges, SWITCHES, switchesNow } = await import("../server/src/lib/switches.ts");
const { signToken } = await import("../server/src/lib/auth.ts");
const clear = () => prisma.switchChange.deleteMany();
after(() => prisma.$disconnect());

async function serve() {
  const { default: express } = await import("express");
  const { default: cookies } = await import("cookie-parser");
  const { switchesApi, switchesPage } = await import("../server/src/routes/switches.ts");
  const { chatsRouter } = await import("../server/src/routes/chats.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const app = express();
  app.use(express.json(), cookies());
  for (const r of [switchesApi, nativeRouter, chatsRouter]) app.use("/api/native", r);
  app.use("/", switchesPage);
  const s = app.listen(0);
  await new Promise((r) => s.once("listening", r));
  return { base: `http://127.0.0.1:${(s.address() as { port: number }).port}`, close: () => s.close() };
}

test("with nothing changed on the page, every setting is exactly what it was", { skip }, async () => {
  await clear();
  await loadSwitches();
  assert.deepEqual({ ...env }, before);
  assert.ok(switchesNow().every((x) => !x.changed && JSON.stringify(x.value) === JSON.stringify(x.railway)));
});

test("the apps get a true or false answer for each, whoever asks", { skip }, async () => {
  await clear();
  await loadSwitches();
  const s = await serve();
  try {
    for (const headers of [{}, { authorization: "Bearer nonsense" }]) {
      const r = await fetch(`${s.base}/api/native/switches`, { headers });
      assert.equal(r.status, 200);
      assert.deepEqual(await r.json(), { switches: { booking: true, chats: true, pastPlaces: true, trips: true, pickForMe: true, siteDishes: false } });
    }
    // Each on its own: one going off leaves the others as they were.
    for (const name of ["trips", "pickForMe"]) {
      assert.equal(await change(name, false, true, "A"), null);
      const said = (await (await fetch(`${s.base}/api/native/switches`)).json()).switches;
      assert.deepEqual(said, { ...before.appSwitches, [name]: false });
      assert.equal(await change(name, null, false, "A"), null);
    }
    assert.deepEqual({ ...env }, before);
  } finally { await clear(); await loadSwitches(); s.close(); }
});

test("a change counts at once, is written down, lasts a restart, and goes back", { skip }, async () => {
  await clear();
  await loadSwitches();
  assert.equal(await change("follows", false, true, "Asha"), null);
  assert.equal(env.follows, false);
  env.follows = true;              // as a server that has just started has it
  await loadSwitches();
  assert.equal(env.follows, false);
  const [c] = await lastChanges();
  assert.deepEqual([c.title, c.from, c.to, c.by], ["Following and public accounts", "On", "Off", "Asha"]);
  // Somebody else's page still shows it on.
  assert.match((await change("follows", false, true, "Ben"))!, /a moment ago/);
  assert.equal((await lastChanges()).length, 1);
  assert.equal(await change("follows", null, false, "Ben"), null);
  assert.equal(env.follows, before.follows);
  assert.equal(switchesNow().find((x) => x.s.name === "follows")!.changed, null);
  // Two at once from the same page: one wins.
  const both = await Promise.all([change("proAskEvery", 3, 1, "A"), change("proAskEvery", 0, 1, "B")]);
  assert.equal(both.filter((e) => e === null).length, 1);
  await clear();
  await loadSwitches();
  assert.deepEqual({ ...env }, before);
});

test("values that make no sense are refused, and ignored if they're already stored", { skip }, async () => {
  await clear();
  await loadSwitches();
  for (const [name, v] of [["chats", "off"], ["chats", 0], ["proAskEvery", -1], ["proAskEvery", 1.5], ["askMonthlyUsd", 6], ["chatsClosedIn", ["ZZZ"]], ["chatsClosedIn", "GBR"], ["minAppVersion", "latest"], ["nothing", true]] as const) {
    const x = switchesNow().find((s) => s.s.name === name);
    assert.ok(await change(name, v, x?.value, "A"), `${name} took ${JSON.stringify(v)}`);
  }
  // Until Apple has said which version is out, or when it's newer than that, nobody is locked out by a number.
  assert.match((await change("minAppVersion", "99.0", "", "A"))!, /App Store/);
  assert.equal(await prisma.switchChange.count(), 0);
  await prisma.switchChange.create({ data: { name: "chats", value: "maybe", by: "A" } });
  await loadSwitches();
  assert.equal(env.appSwitches.chats, true);
  await clear();
});

test("chats off stops them for everyone, and on never opens them in the UK", { skip }, async () => {
  await clear();
  await loadSwitches();
  const s = await serve();
  const user = await prisma.user.create({ data: { email: `switches-${Date.now()}@example.com`, displayName: "Cara", chatsAt: new Date() } });
  const ask = (country: string, method = "GET", path = "/chats") => fetch(`${s.base}/api/native${path}`, {
    method, headers: { authorization: `Bearer ${signToken({ userId: user.id, email: user.email })}`, "x-store-country": country, "x-time-zone": country === "GBR" ? "Europe/London" : "Asia/Dubai" },
  });
  const closed = async (c: string) => (await (await ask(c)).json()).closed === true;
  const canGet = async () => (await prisma.user.findUniqueOrThrow({ where: { id: user.id } })).chatsAt !== null;
  try {
    assert.equal(await closed("ARE"), false);
    await change("chats", false, true, "A");
    assert.equal(await closed("ARE"), true);
    const r = await ask("ARE", "PUT", "/chats/settings");
    assert.deepEqual([r.status, await r.json()], [403, { error: "Chats are off for now. Try again later." }]);
    assert.ok(await canGet(), "nobody loses chats because they were off for a while");
    assert.equal(await closed("GBR"), true);
    await change("chats", true, false, "A");
    assert.equal(await closed("ARE"), false);
    assert.equal(await closed("GBR"), true, "the switch doesn't open the UK");
    assert.equal(await canGet(), false);
    assert.match((await (await ask("GBR", "PUT", "/chats/settings")).json()).error, /your country/);
  } finally {
    await prisma.user.delete({ where: { id: user.id } });
    await clear();
    await loadSwitches();
    s.close();
  }
});

test("only an editor with the code gets in, and only that page knows the sign-in", { skip }, async () => {
  await clear();
  await loadSwitches();
  const s = await serve();
  const said: string[] = [], log = console.log;
  const post = (path: string, body: unknown, cookie = "") => fetch(`${s.base}/switches/${path}`, { method: "POST", headers: { "content-type": "application/json", cookie }, body: JSON.stringify(body) });
  await prisma.user.deleteMany({ where: { email: EDITOR } });
  const editor = await prisma.user.create({ data: { email: EDITOR, displayName: "Dee <b>" } });
  try {
    console.log = (...a) => { said.push(a.join(" ")); };
    const answers = [];
    for (const email of ["nobody@example.com", EDITOR]) { const r = await post("code", { email }); answers.push([r.status, await r.text()]); }
    assert.deepEqual(answers[0], answers[1], "it never says who's an editor");
    console.log = log;
    const codes = said.join("\n").match(/OTP for (\S+): (\d{8})/g)!;
    assert.equal(codes.length, 1);
    const code = codes[0].slice(-8), wrong = code === "12345678" ? "12345679" : "12345678";
    assert.equal((await post("enter", { email: EDITOR, code: wrong })).status, 400);
    assert.equal((await post("enter", { email: "nobody@example.com", code })).status, 400);
    const r = await post("enter", { email: EDITOR, code: `${code.slice(0, 4)} ${code.slice(4)}` });
    assert.equal(r.status, 200);
    const set = r.headers.get("set-cookie")!;
    assert.match(set, /HttpOnly/); assert.match(set, /SameSite=Strict/); assert.match(set, /Path=\/switches/);
    const cookie = set.split(";")[0], token = cookie.split("=")[1];
    assert.equal((await post("enter", { email: EDITOR, code })).status, 400, "a code works once");

    const html = await (await fetch(`${s.base}/switches`, { headers: { cookie } })).text();
    for (const x of SWITCHES) assert.ok(html.includes(`data-name="${x.name}"`), `${x.name} isn't on the page`);
    assert.ok(html.includes("Dee &lt;b&gt;") && !html.includes("Dee <b>"));
    assert.ok(!(await (await fetch(`${s.base}/switches`)).text()).includes("data-name"), "signed out, the page shows no switches");

    assert.equal((await post("set", { name: "booking", value: false, seen: true })).status, 401);
    assert.equal((await post("set", { name: "booking", value: false, seen: true }, `chili_switches=${signToken({ userId: editor.id, email: EDITOR })}`)).status, 401, "an app's sign-in isn't this one");
    assert.equal((await fetch(`${s.base}/api/native/me`, { headers: { authorization: `Bearer ${token}` } })).status, 401, "and this one isn't an app's");
    assert.equal(env.appSwitches.booking, true);
    assert.equal((await post("set", { name: "booking", value: false, seen: true }, cookie)).status, 200);
    assert.equal((await (await fetch(`${s.base}/api/native/switches`)).json()).switches.booking, false);
    assert.equal((await lastChanges())[0].by, "Dee <b>");

    await prisma.user.update({ where: { id: editor.id }, data: { tokensValidAfter: new Date(Date.now() + 5_000) } });
    assert.equal((await post("set", { name: "booking", value: true, seen: false }, cookie)).status, 401, "signed out everywhere");
  } finally {
    console.log = log;
    await prisma.user.deleteMany({ where: { email: EDITOR } });
    await clear();
    await loadSwitches();
    s.close();
  }
});
