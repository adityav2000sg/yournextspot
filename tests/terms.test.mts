import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
process.env.DATABASE_URL ??= "postgresql://nobody@localhost:1/none";
process.env.JWT_SECRET ??= "test-secret-test-secret-test-secret";
const need = createRequire(new URL("../server/package.json", import.meta.url));
const express = need("express");
const { pagesRouter } = await import("../server/src/routes/pages.ts");

test("terms open Apple's licence until ours have a date, then they're ours", async (t) => {
  const app = express(); app.use(pagesRouter);
  const srv = app.listen(0); t.after(() => srv.close());
  const url = `http://localhost:${(srv.address() as { port: number }).port}/terms`;
  delete process.env.TERMS_FROM;
  const before = await fetch(url, { redirect: "manual" });
  assert.equal(before.status, 302);
  assert.match(before.headers.get("location") ?? "", /^https:\/\/www\.apple\.com\/legal\//);
  process.env.TERMS_FROM = "2 January 2027";
  const page = await (await fetch(url)).text();
  delete process.env.TERMS_FROM;
  // The words' own date, whatever day they were put up.
  assert.match(page, /Last updated 31 December 2026/);
  assert.match(page, /crews you've joined/);
  assert.match(page, /This is illegal/);
  assert.doesNotMatch(page, /LAWYER|OWNER|\$\{|\*\*/);
});
