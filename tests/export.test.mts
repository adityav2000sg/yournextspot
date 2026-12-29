import { test } from "node:test";
import assert from "node:assert/strict";
import { csvCell, exportVisit, visitsCsv } from "../server/src/lib/export.ts";

const v = {
  visitDate: new Date("2026-11-27T12:00:00Z"), verdict: 5, rank: 1, moment: "dinner", vibes: ["date night", "loud"], withNames: ["Anousha"],
  note: 'Said "best crab", ever', favoriteItem: "Chilli crab", customName: "Candlenut", customCategory: "restaurant", customCuisine: "Peranakan",
  customArea: "Dempsey", city: "Singapore", country: "SG", lat: 1.3, lng: 103.8,
};

test("a visit reads in words, not codes", () => {
  const e = exportVisit(v);
  assert.equal(e.verdict, "Obsessed");
  assert.equal(e.kind, "Restaurant");
  assert.equal(e.date, "2026-11-27");
  assert.equal(exportVisit({ ...v, customCategory: "coffee", verdict: 1 }).kind, "Café");
  assert.equal(exportVisit({ ...v, verdict: 1 }).verdict, "Never again");
});

test("CSV cells are quoted and formulas defused", () => {
  assert.equal(csvCell("plain"), "plain");
  assert.equal(csvCell('a "b", c'), '"a ""b"", c"');
  assert.equal(csvCell("=HYPERLINK(1)"), "'=HYPERLINK(1)");
  assert.equal(csvCell(["a", "b"]), "a; b");
  assert.equal(csvCell(null), "");
});

test("the CSV has a header, one row per visit, and a BOM for Excel", () => {
  const csv = visitsCsv([v, { ...v, customName: "Atlas", customCategory: "bar", verdict: 4, note: null }]);
  assert.ok(csv.startsWith("﻿Date,Place,Kind"));
  const lines = csv.trim().split("\r\n");
  assert.equal(lines.length, 3);
  assert.match(lines[1], /^2026-11-27,Candlenut,Restaurant,Peranakan,Dempsey,Singapore,SG,Obsessed,1,dinner,date night; loud,Anousha,Chilli crab,"Said ""best crab"", ever",1.3,103.8$/);
  assert.match(lines[2], /,Bar,.*,Would go back,/);
});
