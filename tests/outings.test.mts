import assert from "node:assert/strict";
import test from "node:test";
import { checkBill, editedParts, friendForName, guestsBesides, isPastVisit, outingAlert, stableJson, reconcileTags, sameOuting, sharedChanged, sharedChanges, shares, spreadPatch, type Bill } from "../server/src/lib/outings.ts";

const bill = (b: Partial<Bill>): Bill => ({ currency: "SGD", total: 100, mode: "even", parts: [{ userId: "a" }, { userId: "b" }, { name: "Mei" }], ...b });

test("an even split adds up to the total to the cent", () => {
  const s = shares(bill({}));
  assert.deepEqual(s.map((x) => x.amount), [33.33, 33.33, 33.34]);
  assert.equal(Math.round(s.reduce((t, x) => t + x.amount, 0) * 100), 10000);
  assert.deepEqual(s[2], { name: "Mei", amount: 33.34 });
});

test("money without cents splits into whole amounts that still add up", () => {
  const three = (currency: string, total: number, country?: string) => shares(bill({ currency, total }), country).map((x) => x.amount);
  assert.deepEqual(three("¥", 1000, "JP"), [333, 333, 334]);
  assert.deepEqual(three("₩", 10000), [3333, 3333, 3334]);
  assert.deepEqual(three("¥", 100, "CN"), [33.33, 33.33, 33.34]);
  assert.deepEqual(three("AED", 1000), [333.33, 333.33, 333.34]);
});

test("a split by percent works out each share and the last takes the leftover cent", () => {
  const b = bill({ total: 87.5, mode: "percent", parts: [{ userId: "a", value: 50 }, { userId: "b", value: 33.3 }, { name: "Mei", value: 16.7 }] });
  assert.equal(checkBill(b), null);
  const s = shares(b);
  assert.deepEqual(s.map((x) => x.amount), [43.75, 29.14, 14.61]);
  assert.equal(Math.round(s.reduce((t, x) => t + x.amount, 0) * 100), 8750);
});

test("percentages that don't make 100 are refused, in words", () => {
  const b = bill({ mode: "percent", parts: [{ userId: "a", value: 50 }, { userId: "b", value: 30 }] });
  assert.equal(checkBill(b), "The shares come to 80%, not 100%.");
});

test("amounts must come to the bill, give or take a cent each", () => {
  assert.equal(checkBill(bill({ mode: "amount", total: 120, parts: [{ userId: "a", value: 70 }, { userId: "b", value: 50 }] })), null);
  assert.equal(checkBill(bill({ mode: "amount", total: 120, parts: [{ userId: "a", value: 70 }, { userId: "b", value: 40 }] })), "The shares come to 110, not 120.");
  assert.equal(checkBill(bill({ mode: "amount", total: 100, parts: [{ userId: "a", value: 33.33 }, { userId: "b", value: 33.33 }, { name: "Mei", value: 33.33 }] })), null);
});

test("a share needs a person, nobody twice, and a number unless it's even", () => {
  assert.equal(checkBill(bill({ parts: [{ value: 10 }] })), "Every share needs a person.");
  assert.equal(checkBill(bill({ parts: [{ userId: "a" }, { userId: "a" }] })), "Someone's in the split twice.");
  assert.equal(checkBill(bill({ mode: "amount", parts: [{ userId: "a", value: 100 }, { userId: "b" }] })), "Every share needs a number.");
});

test("the push names the friend and the spot, and fits", () => {
  assert.deepEqual(outingAlert("Priya Sharma", "Bar Cicheti"), { title: "Priya logged Bar Cicheti with you", body: "Were you there? Say yes, then rate it if you like." });
  assert.match(outingAlert(null, "x".repeat(80)).title, /^A friend logged x{39}… with you$/);
});

const cicheti = { key: "I1", name: "Bar Cicheti", lat: 1.2803, lng: 103.8418, applePlaceId: "I1", visitDate: new Date("2026-12-12T12:00:00Z") };

test("the friend's own log of the same night lines up, by Apple place or by name nearby", () => {
  assert.equal(sameOuting(cicheti, { ...cicheti, visitDate: new Date("2026-12-13T02:00:00Z") }), true);
  assert.equal(sameOuting(cicheti, { key: "Bar Cicheti", name: "bar cicheti", lat: 1.2805, lng: 103.8419, applePlaceId: null, visitDate: cicheti.visitDate }), true);
});

test("another day or another venue doesn't", () => {
  assert.equal(sameOuting(cicheti, { ...cicheti, visitDate: new Date("2026-12-15T12:00:00Z") }), false);
  assert.equal(sameOuting(cicheti, { key: "X", name: "Bar Cicheti", lat: 1.31, lng: 103.9, applePlaceId: "X", visitDate: cicheti.visitDate }), false);
});

test("untagging only takes off people who haven't rated it; no second push for a no", () => {
  const current = [
    { userId: "me", status: "joined" as const },
    { userId: "joined", status: "joined" as const },
    { userId: "waiting", status: "invited" as const },
    { userId: "said-no", status: "declined" as const },
  ];
  assert.deepEqual(reconcileTags(current, ["said-no", "new"], "me"), { add: ["new"], remove: ["waiting"] });
  assert.deepEqual(reconcileTags(current, ["me", "joined", "waiting"], "me"), { add: [], remove: [] });
});

test("only the place, the day or the time of day count as a shared change", () => {
  const o = { place: { key: "I1", name: "Bar Cicheti" }, visitDate: cicheti.visitDate, moment: "dinner" };
  assert.equal(sharedChanged(o, { key: "I1", name: "Bar Cicheti", visitDate: cicheti.visitDate, moment: "dinner" }), false);
  assert.equal(sharedChanged(o, { key: "I1", name: "Bar Cicheti", visitDate: new Date("2026-12-11T12:00:00Z"), moment: "dinner" }), true);
  assert.equal(sharedChanged(o, { key: "I1", name: "Bar Cicheti", visitDate: cicheti.visitDate, moment: "late" }), true);
});

test("the app is told what changed, so it can say \"Priya changed the date\"", () => {
  const o = { place: { key: "I1", name: "Bar Cicheti" }, visitDate: cicheti.visitDate, moment: "dinner" };
  assert.deepEqual(sharedChanges(o, { key: "I2", name: "Bar Cicheti", visitDate: new Date("2026-12-11T12:00:00Z"), moment: "dinner" }), ["place", "date"]);
  assert.deepEqual(editedParts("date,bill,nonsense"), ["date", "bill"]);
  assert.deepEqual(editedParts(null), []);
});

const cafe = {
  customName: "Orto", customCategory: "restaurant" as const, customCuisine: "Italian", customArea: "Jumeirah", city: "Dubai", country: "AE",
  lat: 25.2, lng: 55.25, applePlaceId: "I1", visitDate: new Date("2026-12-28T09:00:00Z"), moment: "lunch",
};

test("changing the day leaves everyone's place, and the kind they filed it under, alone", () => {
  assert.deepEqual(spreadPatch(["date"], "I1", cafe), { visitDate: cafe.visitDate });
  assert.deepEqual(spreadPatch(["time"], "I1", cafe), { moment: "lunch" });
  assert.deepEqual(spreadPatch(["place"], "I1", cafe), { customName: "Orto" });
});

test("a different place comes with its kind", () => {
  const p = spreadPatch(["place"], "I0", cafe);
  assert.equal(p.customCategory, "restaurant");
  assert.equal(p.applePlaceId, "I1");
  assert.equal("visitDate" in p, false);
});

test("the same spot under another id isn't a change of place", () => {
  const o = { place: { key: "I1", name: "Orto Cafe", lat: 25.2, lng: 55.25 }, visitDate: cafe.visitDate, moment: null };
  assert.deepEqual(sharedChanges(o, { key: "I9", name: "Orto Cafe", lat: 25.2003, lng: 55.2502, visitDate: cafe.visitDate, moment: null }), []);
  assert.deepEqual(sharedChanges(o, { key: "I9", name: "Orto Cafe", lat: 25.1, lng: 55.2, visitDate: cafe.visitDate, moment: null }), ["place"]);
});

test("a bill read back with its keys reordered still counts as unchanged", () => {
  const sent = { currency: "SGD", total: 186, mode: "percent", parts: [{ userId: "a", value: 40 }] };
  const stored = { mode: "percent", parts: [{ value: 40, userId: "a" }], total: 186, currency: "SGD" };
  assert.equal(stableJson(sent), stableJson(stored));
  assert.notEqual(stableJson(sent), stableJson({ ...stored, total: 187 }));
});

test("a name typed on an old visit means a friend only when it can't be anyone else", () => {
  const friends = [
    { id: "p", displayName: "Priya Shah" }, { id: "k", displayName: "Kai Tan" }, { id: "k2", displayName: "Kai Lim" }, { id: "z", displayName: "Zoë Müller" },
  ];
  assert.equal(friendForName("Priya", friends), "p");
  assert.equal(friendForName("priya s", friends), "p");
  assert.equal(friendForName("Priya Shah", friends), "p");
  assert.equal(friendForName("Priya Kumar", friends), null);
  assert.equal(friendForName("Kai", friends), null);
  assert.equal(friendForName("Kai Lim", friends), "k2");
  assert.equal(friendForName("zoe", friends), "z");
  assert.equal(friendForName("Mum", friends), null);
  assert.equal(friendForName("  ", friends), null);
});

test("a visit more than three days old is a past one", () => {
  const now = Date.parse("2026-12-14T09:00:00Z");
  assert.equal(isPastVisit(new Date("2026-12-13T20:00:00Z"), now), false);
  assert.equal(isPastVisit(new Date("2026-12-01T20:00:00Z"), now), true);
});

test("a typed name that is someone at the table isn't a guest too", () => {
  const people = [{ displayName: "Anousha Rao" }, { displayName: "Aditya Vaidya" }, { displayName: null }];
  assert.deepEqual(guestsBesides(["Anousha", "anousha rao", "Aditya", "Sam", "sam", " Mei "], people), ["Sam", " Mei "]);
  assert.deepEqual(guestsBesides(["Anousha Kapoor"], people), ["Anousha Kapoor"]);
  assert.deepEqual(guestsBesides([], people), []);
});

test("a named share goes to the one person it can mean", async () => {
  const { nameShares } = await import("../server/src/lib/outings.ts");
  const bill = (...parts: object[]) => ({ currency: "S$", total: 100, mode: "even" as const, parts }) as Parameters<typeof nameShares>[0];
  const ana = { id: "a", displayName: "Ana Ong" }, ben = { id: "b", displayName: "Ben Tan" }, ben2 = { id: "c", displayName: "Ben Lee" };
  assert.deepEqual(nameShares(bill({ userId: "b" }, { name: "ana" }), [ana, ben]).parts, [{ userId: "b" }, { userId: "a" }]);
  // Two Bens: "Ben" is nobody, "Ben Lee" is Ben Lee.
  assert.deepEqual(nameShares(bill({ name: "Ben" }, { name: "Ben Lee" }), [ben, ben2]).parts, [{ name: "Ben" }, { userId: "c" }]);
  // Already has a share: the name is somebody else. The same name twice is one person once.
  assert.deepEqual(nameShares(bill({ userId: "a" }, { name: "Ana" }), [ana]).parts, [{ userId: "a" }, { name: "Ana" }]);
  assert.deepEqual(nameShares(bill({ name: "Ana" }, { name: "Ana" }), [ana]).parts, [{ userId: "a" }, { name: "Ana" }]);
  assert.deepEqual(nameShares(bill({ name: "Zed" }), [ana]).parts, [{ name: "Zed" }]);
});
