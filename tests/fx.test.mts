import { test } from "node:test";
import assert from "node:assert/strict";
import { cleanRates, convert } from "../server/src/lib/fx.ts";

test("cleanRates keeps only real rows", () => {
  assert.deepEqual(cleanRates({ USD: 1, SGD: 1.34, bad: 2, GBP: -1, EUR: "0.9", JPY: Infinity }), { USD: 1, SGD: 1.34 });
  assert.deepEqual(cleanRates(null), {});
});

test("convert goes through USD", () => {
  const r = { USD: 1, SGD: 1.35, GBP: 0.75, AED: 3.6725 };
  assert.equal(Math.round(convert(r, 30, "GBP", "SGD")! * 100) / 100, 54);
  assert.equal(Math.round(convert(r, 100, "aed", "sgd")! * 100) / 100, 36.76);
  assert.equal(convert(r, 10, "XYZ", "SGD"), null);
});
