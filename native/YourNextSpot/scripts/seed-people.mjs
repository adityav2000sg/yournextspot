// People to test with, on a Chili server on this Mac only: someone brand new, and someone with hundreds of visits in nine
// currencies. Prints each sign-in token (-localToken) and what Money must say, worked out here and not by the app.
//   node scripts/seed-people.mjs [http://localhost:8099] [visits] [friends, each with 12 visits of their own]
const api = process.argv[2] ?? "http://localhost:8099", many = Number(process.argv[3] ?? 420), pals = Number(process.argv[4] ?? 0);
if (!["localhost", "127.0.0.1"].includes(new URL(api).hostname)) throw new Error("Only a server on this Mac");
const call = async (method, path, token, body) => {
  const r = await fetch(api + "/api/native" + path, { method, headers: { "Content-Type": "application/json", ...(token && { Authorization: "Bearer " + token }) }, body: body && JSON.stringify(body) });
  if (!r.ok) throw new Error(`${method} ${path}: ${r.status} ${await r.text()}`);
  const t = await r.text(); return t ? JSON.parse(t) : null;
};
const person = (name) => call("POST", "/auth/dev", null, { name: `${name} ${Math.random().toString(36).slice(2, 7)}` });
// city, area, country, lat, lng, how the app saves a cost there, decimals, typical spend
const cities = [
  ["Dubai", "Al Quoz", "AE", 25.1412, 55.2266, (n) => `${n} AED`, 2, 310], ["Mumbai", "Bandra West", "IN", 19.0596, 72.8295, (n) => `₹${n}`, 2, 2400],
  ["Tokyo", "Shibuya", "JP", 35.6595, 139.7005, (n) => `¥${n}`, 0, 8600], ["Singapore", "Tanjong Pagar", "SG", 1.2766, 103.8458, (n) => `S$${n}`, 2, 96],
  ["London", "Soho", "GB", 51.5137, -0.1337, (n) => `£${n}`, 2, 58], ["Bali", "Ubud", "ID", -8.5069, 115.2625, (n) => `Rp${n}`, 0, 240000],
  ["New York", "West Village", "US", 40.7358, -74.0036, (n) => `$${n}`, 2, 84], ["Warsaw", "Śródmieście", "PL", 52.2297, 21.0122, (n) => `zł${n}`, 2, 130],
  ["Lisbon", "Chiado", "PT", 38.7107, -9.1427, (n) => `€${n}`, 2, 41],
];
const code = { AE: "AED", IN: "INR", JP: "JPY", SG: "SGD", GB: "GBP", ID: "IDR", US: "USD", PL: "PLN", PT: "EUR" };
let seed = 7; const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const fresh = await person("Nina New"), heavy = await person("Hari Hundreds");
const sum = {}, year = {}, now = Date.now(), thisYear = new Date().getFullYear(); let costed = 0, justMe = 0; const spots = new Set();
for (let i = 0; i < many; i++) {
  const [city, area, country, lat, lng, write, dec, typical] = cities[i % cities.length], n = Math.floor(rnd() * 30);
  const kind = ["restaurant", "coffee", "bar"][n % 3], key = `seed-${country}-${n}`; spots.add(key);
  const when = new Date(now - Math.floor(rnd() * 700) * 864e5 - 36e5), answers = { _day: when.toISOString().slice(0, 10) };
  if (rnd() < 0.7) {
    const v = Number((typical * (0.2 + rnd() * 6)).toFixed(dec)); costed++;
    answers.cost = write(Number.isInteger(v) ? String(v) : v.toFixed(2));
    const c = code[country]; sum[c] = (sum[c] ?? 0) + v; if (Number(answers._day.slice(0, 4)) === thisYear) year[c] = (year[c] ?? 0) + v;
  }
  if (rnd() < 0.05) justMe++, (answers._me = "1");
  const me = answers._me === "1"; delete answers._me;
  await call("PUT", `/visits/${crypto.randomUUID()}`, heavy.token, {
    place: { key, name: `${["Casa", "The", "Little", "Old"][n % 4]} ${["Lantern", "Fig", "Anchor", "Pepper", "Orchard"][n % 5]} ${n} ${city}`, experience: kind, cuisine: kind === "restaurant" ? ["Italian", "Indian", "Japanese"][n % 3] : null, area, city, country, lat: lat + n * 0.0013, lng: lng + ((n * 7) % 30) * 0.0011 },
    visitDate: when.toISOString(), verdict: 1 + ((n * 3 + (i % 2)) % 5), moment: "Dinner", vibes: n % 2 ? ["Cosy"] : [], answers, withNames: [], note: n % 4 ? "" : "Corner table.", justMe: me,
  });
}
for (let f = 0; f < pals; f++) {
  const p = await person(["Maya", "Omar", "Leah", "Kofi", "Ines", "Ravi"][f % 6] + " " + String.fromCharCode(65 + (f % 26)));
  await call("POST", `/friends/${p.user.id}/request`, heavy.token, {}); await call("POST", `/friends/${heavy.user.id}/accept`, p.token, {});
  for (let i = 0; i < 12; i++) {
    const [city, area, country, lat, lng] = cities[(f + i) % cities.length], n = (f * 5 + i * 3) % 30, kind = ["restaurant", "coffee", "bar"][n % 3], when = new Date(now - (f + i * 9) * 864e5 - 72e5);
    await call("PUT", `/visits/${crypto.randomUUID()}`, p.token, {
      place: { key: `seed-${country}-${n}`, name: `${["Casa", "The", "Little", "Old"][n % 4]} ${["Lantern", "Fig", "Anchor", "Pepper", "Orchard"][n % 5]} ${n} ${city}`, experience: kind, cuisine: kind === "restaurant" ? ["Italian", "Indian", "Japanese"][n % 3] : null, area, city, country, lat: lat + n * 0.0013, lng: lng + ((n * 7) % 30) * 0.0011 },
      visitDate: when.toISOString(), verdict: 1 + ((f + i) % 5), moment: "Dinner", vibes: [], answers: { _day: when.toISOString().slice(0, 10) }, withNames: [], note: "",
    });
  }
}
const tidy = (o) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, Number(v.toFixed(2))]));
console.log(JSON.stringify({ new: { token: fresh.token }, heavy: { token: heavy.token, visits: many, friends: pals, spots: spots.size, justMe, costed, everByCurrency: tidy(sum), thisYearByCurrency: tidy(year) } }, null, 2));
