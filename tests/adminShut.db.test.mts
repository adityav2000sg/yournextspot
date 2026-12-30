import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import test from "node:test";

// Every route with /admin/ in it, found in the routers themselves so a new one is checked too, refuses anyone who isn't
// in ADMIN_EMAILS. Skipped without a database; CI has one.
const skip = !process.env.DATABASE_URL;
const EDITOR = "editor-admin-shut@example.com";
process.env.ADMIN_EMAILS = [process.env.ADMIN_EMAILS, EDITOR].filter(Boolean).join(",");

type Layer = { route?: { path: string | string[]; methods: Record<string, boolean> } };

test("nobody but an editor gets into an admin route", { skip }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use(express.json());
  app.use("/api/native", (await import("../server/src/routes/native.ts")).nativeRouter);   // first: the old web app has a /me too
  const found: { method: string; path: string }[] = [];
  const dir = new URL("../server/src/routes/", import.meta.url);
  let written = 0;
  for (const f of readdirSync(dir).filter((f) => f.endsWith(".ts"))) {
    written += (readFileSync(new URL(f, dir), "utf8").match(/\.(get|post|put|patch|delete)\(\s*["'`][^"'`]*\/admin\//g) ?? []).length;
    for (const r of Object.values(await import(new URL(f, dir).href)) as { stack?: Layer[] }[]) {
      if (typeof r !== "function" || !Array.isArray(r.stack)) continue;
      app.use("/api/native", r as never);
      for (const { route } of r.stack) {
        if (!route) continue;
        for (const path of [route.path].flat()) {
          if (!String(path).includes("/admin/")) continue;
          for (const method of Object.keys(route.methods)) found.push({ method: method.toUpperCase(), path });
        }
      }
    }
  }
  assert.equal(found.length, written, "every admin route written down is one this test found");
  assert.ok(found.length >= 19, `only ${found.length} admin routes found`);

  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}/api/native`;
  const email = `shut-${Date.now()}@example.com`;
  await prisma.user.deleteMany({ where: { email: EDITOR } });
  const [user, editor] = await Promise.all([email, EDITOR].map((e) => prisma.user.create({ data: { email: e, displayName: "Anyone" } })));
  const as = (u: { id: string; email: string }) => ({ authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}` });
  const ask = (method: string, path: string, headers: Record<string, string>, body = "{}") =>
    fetch(base + path.replace(/:\w+/g, user.id), {
      method, headers: { ...headers, "content-type": "application/json" }, ...(method === "GET" ? {} : { body }),
    });
  try {
    for (const { method, path } of found) {
      const r = await ask(method, path, as(user));
      assert.equal(r.status, 403, `${method} ${path} let someone in`);
      assert.deepEqual(Object.keys(await r.json()), ["error"], `${method} ${path} says more than no`);
      assert.equal((await ask(method, path, {})).status, 401, `${method} ${path} without a sign-in`);
    }
    assert.equal((await ask("GET", "/place-photo/candidates?name=A&lat=1&lng=1", as(user))).status, 403, "choosing covers for everyone");
    // The same request from an editor isn't refused, so the 403s above mean something.
    assert.equal((await ask("GET", "/admin/reports", as(editor))).status, 200);
    // The app shows the admin pages only when this says so.
    const seen = async (u: { id: string; email: string }) => (await (await ask("GET", "/me", as(u))).json()).user.admin;
    assert.equal(await seen(user), false);
    assert.equal(await seen(editor), true);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: [user.id, editor.id] } } });
    server.close();
  }
});
