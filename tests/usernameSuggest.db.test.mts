import assert from "node:assert/strict";
import test from "node:test";
import { usernameIdeas, usernameProblem } from "../server/src/lib/usernames.ts";

test("ideas come from the name, are all allowed, and never show an email", () => {
  assert.equal(usernameIdeas("Maya Khan")[0], "mayakhan");
  assert.equal(usernameIdeas("Zoë")[0], "zoe");
  assert.deepEqual(usernameIdeas("maya.k1990", "maya.k1990@gmail.com"), []);
  assert.deepEqual(usernameIdeas("maya@gmail.com"), []);
  assert.deepEqual(usernameIdeas("محمد"), []);
  assert.deepEqual(usernameIdeas(null), []);
  for (const n of ["Maya Khan", "Jean-Luc Picard", "Li", "Bartholomew Featherstonehaugh-Cholmondeley", "Chili Support"])
    for (const u of usernameIdeas(n)) assert.equal(usernameProblem(u), null, `${n}: ${u}`);
});

test("suggest skips taken names, returns yours if you have one, and saves nothing", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { peopleRouter } = await import("../server/src/routes/people.ts");
  const { signToken } = await import("../server/src/lib/auth.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use("/native", peopleRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const last = "q" + Math.random().toString(36).slice(2, 8).replace(/[^a-z]/g, "x");
  const make = (n: number, username?: string) => prisma.user.create({ data: { email: `sug-${last}-${n}@example.com`, displayName: `Maya ${last}`, username } });
  const [a, b] = [await make(1, `maya${last}`), await make(2)];
  const ask = async (u: { id: string; email: string }) => {
    const r = await fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/native/username/suggest`, { headers: { authorization: `Bearer ${signToken({ userId: u.id, email: u.email })}` } });
    assert.equal(r.status, 200);
    return ((await r.json()) as { username: string | null }).username;
  };
  try {
    assert.equal(await ask(a), `maya${last}`);
    assert.equal(await ask(b), `maya.${last}`);
    assert.equal((await prisma.user.findUnique({ where: { id: b.id } }))!.username, null);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: [a.id, b.id] } } });
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.$disconnect();
  }
});
