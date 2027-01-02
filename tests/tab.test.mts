import assert from "node:assert/strict";
import test from "node:test";
import { debtsOf, fewestPayments, nameKey, pot, showMoney } from "../server/src/lib/tab.ts";

const bill = { currency: "S$", total: 100, mode: "even" as const, parts: [{ userId: "a" }, { userId: "b" }, { name: "Arjun  K" }] };
const at = new Date("2026-12-28");

test("each share is owed to whoever paid, to the cent", () => {
  assert.deepEqual(debtsOf(bill, "SG", null, []), []);
  const d = debtsOf(bill, "SG", "u:a", []);
  assert.deepEqual(d.map((x) => [x.debtor, x.cents]), [["u:b", 3333], ["n:arjun k", 3334]]);
  assert.equal(debtsOf(bill, "SG", "n:arjun k", []).reduce((s, x) => s + x.cents, 0), 6666);
});

test("a tick settles a share, a claim doesn't, and a bill changed later leaves the difference", () => {
  const mark = { debtor: "u:b", payer: "u:a", cents: 3333, claimed: false, createdAt: at };
  assert.equal(debtsOf(bill, "SG", "u:a", [mark])[0].cents, 0);
  assert.deepEqual(debtsOf(bill, "SG", "u:a", [{ ...mark, claimed: true }]).map((x) => [x.cents, x.claimed])[0], [3333, true]);
  assert.equal(debtsOf({ ...bill, total: 130 }, "SG", "u:a", [mark])[0].cents, 1000);
  // Somebody else paid after all: that tick was about the wrong person.
  assert.equal(debtsOf(bill, "SG", "n:arjun k", [mark]).find((x) => x.debtor === "u:b")!.cents, 3333);
});

test("somebody who paid and comes off the split gets it all back", () => {
  const two = { ...bill, parts: [{ userId: "a" }, { name: "Arjun K" }] };
  const mark = { debtor: "u:b", payer: "u:a", cents: 3333, claimed: false, createdAt: at };
  const back = (marks: (typeof mark)[], b: Parameters<typeof debtsOf>[0] = two) => debtsOf(b, "SG", "u:a", marks).filter((d) => d.debtor !== "n:arjun k").map((d) => [d.debtor, d.payer, d.share, d.cents, d.back]);
  assert.deepEqual(back([mark]), [["u:a", "u:b", 3333, 3333, true]]);
  assert.deepEqual(back([mark], { ...bill, mode: "amount" as const, parts: [{ userId: "a", value: 100 }, { userId: "b", value: 0 }] }), [["u:a", "u:b", 3333, 3333, true]]);
  // Never paid, only said so, or paid somebody who didn't pay the bill after all.
  assert.deepEqual(back([]), []);
  assert.deepEqual(back([{ ...mark, claimed: true }]), []);
  assert.deepEqual(back([{ ...mark, payer: "u:c" }]), []);
  // Given back, then put on the split again: the whole share is owed again.
  const sent = { debtor: "u:a", payer: "u:b", cents: 3333, claimed: false, createdAt: new Date(at.getTime() + 1000) };
  assert.deepEqual(back([mark, sent]), [["u:a", "u:b", 3333, 0, true]]);
  assert.equal(debtsOf(bill, "SG", "u:a", [mark, sent]).find((d) => d.debtor === "u:b")!.cents, 3333);
});

test("the fewest payments leave everyone square", () => {
  const owes = (debtor: string, payer: string, cents: number) => ({ debtor, payer, cents });
  // Round in a circle: nothing to pay.
  assert.deepEqual(fewestPayments([owes("a", "b", 5), owes("b", "c", 5), owes("c", "a", 5)]), []);
  const two = fewestPayments([owes("a", "x", 600), owes("b", "y", 600), owes("b", "x", 100), owes("a", "y", 100)]);
  assert.equal(two.length, 2);
  for (let r = 0; r < 200; r++) {
    const n = 2 + (r % 9), debts = Array.from({ length: 12 }, () => owes(`p${Math.floor(Math.random() * n)}`, `p${Math.floor(Math.random() * n)}`, 1 + Math.floor(Math.random() * 40) * 100)).filter((d) => d.debtor !== d.payer);
    const net = new Map<string, number>(), add = (k: string, c: number) => net.set(k, (net.get(k) ?? 0) + c);
    for (const d of debts) { add(d.debtor, -d.cents); add(d.payer, d.cents); }
    const people = [...net.values()].filter(Boolean).length, pays = fewestPayments(debts);
    for (const p of pays) { assert.ok(p.cents > 0 && p.from !== p.to); add(p.from, p.cents); add(p.to, -p.cents); }
    assert.ok([...net.values()].every((c) => c === 0));
    assert.ok(pays.length <= Math.max(0, people - 1));
  }
  assert.ok(fewestPayments(Array.from({ length: 20 }, (_, i) => owes(`p${i}`, "host", 100 + i))).length <= 20);
});

test("money is written as the app writes it", () => {
  assert.equal(showMoney("S$", 9330, "SG"), "S$93.30");
  assert.equal(showMoney("¥", 625000, "JP"), "¥6250");
  assert.equal(showMoney("¥", 625050, "CN"), "¥6250.50");
  assert.equal(showMoney("AED", -4000), "−40.00 AED");
  assert.notEqual(pot("¥", "JP"), pot("¥", "CN"));
  // The same money, written two ways, is one sum; the same sign for two kinds of money is two.
  assert.equal(pot("$", "US"), pot("USD", "SG"));
  assert.equal(pot("S$", "SG"), pot("SGD", "US"));
  assert.equal(pot("¥", "JP"), pot("JPY", "SG"));
  assert.equal(pot("¥", "CN"), pot("CNY", "JP"));
  assert.notEqual(pot("$", "US"), pot("$", "CA"));
  assert.equal(pot("$", "CA"), pot("C$", "CA"));
  assert.notEqual(pot("Rs", "PK"), pot("Rs", "LK"));
  assert.notEqual(pot("kr", "SE"), pot("$", "US"));
  assert.equal(nameKey(" Arjun  K "), "n:arjun k");
});
