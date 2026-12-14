import assert from "node:assert/strict";
import test from "node:test";
import express from "express";
import { catchAsyncErrors, finalErrorHandler } from "../server/src/lib/asyncErrors.ts";

test("a throw inside an async handler becomes a 500 JSON answer, not an unhandled rejection", async (t) => {
  const rejections: unknown[] = [];
  const onRejection = (r: unknown) => rejections.push(r);
  process.on("unhandledRejection", onRejection);

  const app = express();
  app.use(express.json());
  const api = express.Router();
  const inner = express.Router();
  inner.get("/boom", async () => { throw new Error("database is down"); });
  inner.get("/bare", async () => { await Promise.reject(undefined); });
  inner.get("/fine", async (_req, res) => { res.json({ ok: true }); });
  // Async middleware (like requireAuth) that throws before the route runs.
  const guard = async (req: express.Request, _res: express.Response, next: express.NextFunction) => {
    if (req.query.fail) throw new Error("lookup failed");
    next();
  };
  api.use("/inner", guard, inner);
  app.use("/api", api);
  app.post("/echo", (req, res) => { res.json(req.body); });
  catchAsyncErrors(app);
  app.use(finalErrorHandler);

  const errors: unknown[] = [];
  const realError = console.error;
  console.error = (...args: unknown[]) => { errors.push(args); };
  const server = app.listen(0);
  t.after(() => { server.close(); console.error = realError; process.off("unhandledRejection", onRejection); });
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;

  const boom = await fetch(`${base}/api/inner/boom`);
  assert.equal(boom.status, 500);
  assert.deepEqual(await boom.json(), { error: "Something went wrong on our side." });

  const bare = await fetch(`${base}/api/inner/bare`);
  assert.equal(bare.status, 500, "a rejection with no reason is still an error");

  const guarded = await fetch(`${base}/api/inner/fine?fail=1`);
  assert.equal(guarded.status, 500, "async middleware is covered too");

  const fine = await fetch(`${base}/api/inner/fine`);
  assert.equal(fine.status, 200);
  assert.deepEqual(await fine.json(), { ok: true });

  const badJson = await fetch(`${base}/echo`, { method: "POST", headers: { "content-type": "application/json" }, body: "{nope" });
  assert.equal(badJson.status, 400, "body-parser errors keep their 4xx");
  assert.deepEqual(await badJson.json(), { error: "Check the request." });

  await new Promise((r) => setTimeout(r, 20));
  assert.equal(rejections.length, 0);
  assert.equal(errors.length, 3, "each server error is logged once");
});

test("wrapping twice is harmless and keeps error middleware recognisable", async (t) => {
  const app = express();
  app.get("/x", async () => { throw new Error("x"); });
  let seen = 0;
  app.use((err: unknown, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
    seen++;
    res.status(500).json({ error: String((err as Error).message) });
  });
  catchAsyncErrors(app);
  catchAsyncErrors(app);
  const server = app.listen(0);
  t.after(() => server.close());
  const r = await fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/x`);
  assert.equal(r.status, 500);
  assert.deepEqual(await r.json(), { error: "x" });
  assert.equal(seen, 1);
});
