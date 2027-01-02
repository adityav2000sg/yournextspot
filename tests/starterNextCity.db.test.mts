import assert from "node:assert/strict";
import test from "node:test";
import { neighbourPlaces } from "../server/src/lib/cityPlan.ts";

const ALL = ["restaurant", "coffee", "bar"] as const;
const GURUGRAM = { lat: 28.46, lng: 77.03 };

test("a city beside a big one gets that city's places, never one across a border or far off", () => {
  const from = (lat: number, lng: number, country: string, city: string) => [...new Set(neighbourPlaces({ lat, lng }, country, city, ALL).map((p) => p.city))];
  assert.deepEqual(from(28.46, 77.03, "IN", "Gurugram"), ["New Delhi"]);
  assert.deepEqual(from(28.57, 77.32, "IN", "Noida"), ["New Delhi"]);
  assert.deepEqual(from(19.22, 72.98, "IN", "Thane"), ["Mumbai"]);
  assert.deepEqual(from(19.03, 73.03, "IN", "Navi Mumbai"), ["Mumbai"]);
  assert.deepEqual(from(40.72, -74.05, "us", "Jersey City"), ["New York"]);
  assert.deepEqual(from(25.35, 55.42, "AE", "Sharjah"), ["Dubai"]);
  assert.deepEqual(from(1.49, 103.74, "MY", "Johor Bahru"), [], "Singapore is another country");
  assert.deepEqual(from(21.15, 79.09, "IN", "Nagpur"), []);
  const mumbai = neighbourPlaces({ lat: 19.22, lng: 72.98 }, "IN", "Thane", ALL);
  assert.equal(new Set(mumbai.map((p) => p.name)).size, mumbai.length, "nowhere twice");
  for (const k of ALL) assert.ok(mumbai.some((p) => p.kind === k), k);
});

test("GET /starter says which city a place is in, and only to an app that can show it", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { discoverRouter } = await import("../server/src/routes/discover.ts");
  const { default: express } = await import("express");
  const email = "starter-next-city@example.com";
  await prisma.user.deleteMany({ where: { email } });
  const user = await prisma.user.create({ data: { email } as never });
  const server = express().use(discoverRouter).listen(0);
  try {
    const ask = async (q: Record<string, string>) => {
      const r = await fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/starter?${new URLSearchParams(q)}`, { headers: { Authorization: `Bearer ${signToken({ userId: user.id, email } as never)}` } });
      assert.equal(r.status, 200);
      return ((await r.json()) as { places: { name: string; kind: string; why: string; city?: string }[] }).places;
    };
    const open = await fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/starter?city=Singapore`);
    assert.equal(open.status, 200, "setup offers places to try before there's an account");
    assert.ok(((await open.json()) as { places: unknown[] }).places.length > 0);
    const at = { lat: String(GURUGRAM.lat), lng: String(GURUGRAM.lng) };
    assert.deepEqual(await ask({ city: "Gurugram" }), []);
    assert.deepEqual(await ask({ city: "Gurugram", ...at }), [], "the first-open grid sends where it is, and would call them Gurugram's");
    const next = await ask({ city: "Gurugram", country: "IN", ...at });
    assert.ok(next.length >= 12 && next.every((p) => p.city === "New Delhi" && p.why));
    const dubai = await ask({ city: "Dubai", country: "AE", lat: "25.08", lng: "55.31" });
    assert.ok(dubai.length === 24 && dubai.every((p) => !p.city));
    const sharjah = await ask({ city: "Sharjah", country: "AE", lat: "25.35", lng: "55.42" });
    assert.ok(!sharjah[0].city && sharjah.slice(1).every((p) => p.city === "Dubai"), "its own comes first");
  } finally {
    server.close();
    await prisma.user.deleteMany({ where: { email } });
    await prisma.$disconnect();
  }
});
