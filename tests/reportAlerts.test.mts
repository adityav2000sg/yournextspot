import assert from "node:assert/strict";
import test from "node:test";
import { fromChili } from "../server/src/lib/email.ts";
import { reportAlert } from "../server/src/lib/editors.ts";

test("a report's push says what kind and how many wait, never who or what was written", () => {
  assert.deepEqual(reportAlert("comment", "spam", 1), { title: "Someone reported a comment", body: "1 report is waiting in Profile > Reports." });
  assert.deepEqual(reportAlert("message", "illegal", 3), { title: "Reported as illegal: look first", body: "It's a message. 3 reports are waiting in Profile > Reports." });
  assert.deepEqual(reportAlert("person", "child", 1), { title: "A child may be in danger: look now", body: "It's a person. 1 report is waiting in Profile > Reports." });
});

test("only a report that has waited most of a day is reminded about", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { remindOfReports } = await import("../server/src/lib/editors.ts");
  const was = await remindOfReports();
  const at = (h: number) => new Date(Date.now() - h * 3_600_000);
  const made = await Promise.all([at(1), at(21), at(50)].map((createdAt) => prisma.contentReport.create({ data: { reason: "spam", createdAt } })));
  const closed = await prisma.contentReport.create({ data: { reason: "spam", createdAt: at(50), status: "dismissed" } });
  assert.equal(await remindOfReports(), was + 2);
  await prisma.contentReport.deleteMany({ where: { id: { in: [...made, closed].map((r) => r.id) } } });
});

test("a daily job runs once a day, however often the server starts", { skip: !process.env.DATABASE_URL }, async () => {
  const { prisma } = await import("../server/src/prisma.ts");
  const { firstToday } = await import("../server/src/lib/onceADay.ts");
  const job = `test-${Date.now()}`;
  const asked = await Promise.all([1, 2, 3].map(() => firstToday(job, "2026-12-30")));
  assert.equal(asked.filter(Boolean).length, 1);
  assert.equal(await firstToday(job, "2026-12-30"), false);
  assert.equal(await firstToday(job, "2026-12-31"), true);
  await prisma.serverState.delete({ where: { key: `daily:${job}` } });
  await prisma.$disconnect();
});

test("emails come from Chili, at the address that's set", () => {
  assert.equal(fromChili("Old Name <hi@example.com>"), "Chili <hi@example.com>");
  assert.equal(fromChili("hi@example.com"), "Chili <hi@example.com>");
});
