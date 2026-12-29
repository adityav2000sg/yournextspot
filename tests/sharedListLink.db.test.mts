import assert from "node:assert/strict";
import test from "node:test";

test("a shared list opens from its plain link and from the app's twice-encoded one, and stays shut once unshared", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { nativeRouter } = await import("../server/src/routes/native.ts");
  const { default: express } = await import("express");
  const app = express();
  app.use("/native", nativeRouter);
  const server = app.listen(0);
  await new Promise((r) => server.once("listening", r));
  const id = Math.random().toString(36).slice(2, 8).padEnd(6, "x");
  const token = `a-${id}_b9`;
  const user = await prisma.user.create({ data: { email: `list-${id}@example.com`, displayName: "List Owner" } });
  const list = await prisma.placeList.create({ data: { userId: user.id, clientKey: `k-${id}`, name: "Ramen", shared: true, shareToken: token } });
  const open = (t: string) => fetch(`http://127.0.0.1:${(server.address() as { port: number }).port}/native/lists/shared/${t}`).then((r) => r.status);
  try {
    assert.equal(await open(token), 200);
    assert.equal(await open(token.replace("-", "%2D").replace("_", "%5F")), 200);
    assert.equal(await open(token.replace("-", "%252D").replace("_", "%255F")), 200);
    assert.equal(await open("nothing-here"), 404);
    assert.equal(await open("%25E0%25A4"), 404);
    await prisma.placeList.update({ where: { id: list.id }, data: { shared: false } });
    assert.equal(await open(token.replace("-", "%252D")), 404);
  } finally {
    await prisma.user.delete({ where: { id: user.id } });
    server.closeAllConnections();
    await new Promise((r) => server.close(r));
    await prisma.$disconnect();
  }
});
