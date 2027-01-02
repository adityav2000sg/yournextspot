// Made-up people for JourneyUITests, on a Chili server on this Mac only, then the steps with their sign-ins filled in.
//   node scripts/journey-people.mjs http://localhost:PORT <folder of steps> <folder to write them to>
// Ana has gone out for two months and hasn't opened Chili for eight days. Ben is a friend who went out meanwhile, and owes her
// for one dinner. Cat has asked to be her friend. Dia has just signed up and has nothing.
import { readdirSync, readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { join } from "node:path";
const [api, from, to] = process.argv.slice(2);
if (!["localhost", "127.0.0.1"].includes(new URL(api).hostname)) throw new Error("Only a server on this Mac");
const call = async (method, path, who, body) => {
  const r = await fetch(api + "/api/native" + path, { method, headers: { "Content-Type": "application/json", ...(who && { Authorization: "Bearer " + who.token }) }, body: body && JSON.stringify(body) });
  if (!r.ok) throw new Error(`${method} ${path}: ${r.status} ${await r.text()}`);
  const t = await r.text(); return t ? JSON.parse(t) : {};
};
const tag = Math.random().toString(36).slice(2, 5).replace(/^./, (c) => c.toUpperCase());
const person = async (first) => { const d = await call("POST", "/auth/dev", null, { name: `${first} ${tag}` }); return { id: d.user.id, name: d.user.displayName ?? `${first} ${tag}`, token: d.token }; };
const ana = await person("Ana"), ben = await person("Ben"), cat = await person("Cat"), dia = await person("Dia");
await call("POST", `/friends/${ben.id}/request`, ana, {}); await call("POST", `/friends/${ana.id}/accept`, ben, {});
await call("POST", `/friends/${ana.id}/request`, cat, {});
const place = (name, experience, cuisine, area, lat, lng) => ({ key: "j-" + name.toLowerCase().replace(/[^a-z]+/g, "-"), name, experience, cuisine, area, city: "Dubai", country: "AE", lat, lng });
const P = {
  orfali: place("Orfali Bros", "restaurant", "Middle Eastern", "Wasl 51", 25.2042, 55.2497), kinoya: place("Kinoya", "restaurant", "Japanese", "The Greens", 25.0939, 55.1722),
  ravi: place("Ravi Restaurant", "restaurant", "Pakistani", "Satwa", 25.2297, 55.2731), threefils: place("3Fils", "restaurant", "Asian", "Jumeirah Fishing Harbour", 25.2029, 55.2367),
  nightjar: place("Nightjar Coffee", "coffee", "Café", "Alserkal Avenue", 25.1426, 55.2256), zuma: place("Zuma", "restaurant", "Japanese", "DIFC", 25.2135, 55.2817),
  galaxy: place("Galaxy Bar", "bar", "Cocktail bar", "DIFC", 25.2118, 55.2803), boon: place("Boon Coffee", "coffee", "Café", "Jumeirah Lakes Towers", 25.0706, 55.1397), lila: place("Lila Taqueria", "restaurant", "Mexican", "Jumeirah", 25.1857, 55.2319),
};
const visit = async (who, p, daysAgo, verdict, moment, note = "", dishes = []) => {
  const key = crypto.randomUUID(), at = new Date(Date.now() - daysAgo * 864e5);
  await call("PUT", "/visits/" + key, who, { place: p, visitDate: at.toISOString(), verdict, moment, vibes: [], answers: { _day: at.toISOString().slice(0, 10), ...(dishes.length && { dishes: JSON.stringify(dishes.map((name) => ({ name, qty: 1 }))), order: dishes.join(", ") }) }, withNames: [], note });
  return key;
};
await visit(ana, P.nightjar, 61, 4, "Coffee"); await visit(ana, P.ravi, 52, 5, "Dinner", "Go late, it's cooler outside.", ["Mutton peshawari"]); await visit(ana, P.kinoya, 40, 5, "Dinner", "", ["Shio ramen"]);
await visit(ana, P.galaxy, 33, 3, "Drinks"); await visit(ana, P.nightjar, 25, 4, "Coffee"); await visit(ana, P.threefils, 18, 4, "Dinner");
const dinner = await visit(ana, P.orfali, 8, 5, "Dinner", "Book two weeks ahead.", ["Shish barak"]);
const split = { currency: "AED", total: 640, mode: "even", parts: [{ userId: ana.id, name: ana.name }, { userId: ben.id, name: ben.name }] };
const { outing } = await call("PUT", `/outings/by-visit/${dinner}`, ana, { friendIds: [ben.id], bill: split });
await call("PUT", `/outings/${outing.id}/payer`, ana, { who: "u:" + ana.id });
// Ben answers it two days later, and goes out twice himself.
const his = crypto.randomUUID(), when = new Date(Date.now() - 8 * 864e5);
await call("PUT", "/visits/" + his, ben, { place: P.orfali, visitDate: when.toISOString(), verdict: 4, moment: "Dinner", vibes: [], answers: { _day: when.toISOString().slice(0, 10) }, withNames: [ana.name], note: "", outingId: outing.id });
await visit(ben, P.lila, 5, 5, "Dinner", "Sit at the bar.", ["Birria tacos"]); await visit(ben, P.boon, 2, 4, "Coffee"); await visit(ben, P.zuma, 30, 4, "Dinner");
const signed = { ana, ben, cat, dia }, common = `-onboarded YES -asked.sharePhotos YES -asked.account YES -whatsnew.seen 9 -api ${api}`;
mkdirSync(to, { recursive: true });
for (const f of readdirSync(from).filter((f) => f.endsWith(".txt"))) {
  let t = readFileSync(join(from, f), "utf8").replaceAll("{kept}", common);
  for (const [k, p] of Object.entries(signed)) t = t.replaceAll(`{${k}}`, `${common} -localToken ${p.token}`).replaceAll(`{${k}.name}`, p.name);
  writeFileSync(join(to, f), t);
}
console.log(Object.entries(signed).map(([k, p]) => `${k}: ${p.name}`).join(", "));
