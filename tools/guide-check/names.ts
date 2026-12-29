/** Prints what check.swift looks up: "city|lat|lng|kind|name", every local favourite (or `all`), once each. */
import { readFileSync } from "node:fs";
import { GUIDE_CITY_PLACES } from "../../server/src/data/guideCityPlaces.js";
import { cityKey, GUIDE_ENTRIES } from "../../server/src/lib/guide.js";

const at = new Map(GUIDE_CITY_PLACES.trim().split("\n").map((r) => { const [n, , lat, lng] = r.split("|"); return [cityKey(n), `${lat}|${lng}`]; }));
if (process.argv[2] === "try") { console.log(readFileSync(new URL("try.txt", import.meta.url), "utf8").trim()); process.exit(0); }
const only = process.argv[2] ?? "local", seen = new Set<string>();
for (const e of GUIDE_ENTRIES) {
  const where = at.get(cityKey(e.city));
  if (!where || !(only === "all" || (only === "local" ? e.list.local : e.list.id === only))) continue;
  const row = `${e.city}|${where}|${e.kind}|${e.name}`;
  if (!seen.has(row)) { seen.add(row); console.log(row); }
}
