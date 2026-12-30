import { prisma } from "../prisma.js";

/**
 * True for the first server to ask for this job on this day. Kept in the database, because every deploy starts the
 * server again: on 30 December the daily numbers went out three times that way.
 */
export async function firstToday(job: string, day: string): Promise<boolean> {
  const n = await prisma.$executeRaw`
    INSERT INTO "ServerState" ("key", "data", "updatedAt") VALUES (${`daily:${job}`}, to_jsonb(${day}::text), now())
    ON CONFLICT ("key") DO UPDATE SET "data" = EXCLUDED."data", "updatedAt" = now() WHERE "ServerState"."data" <> EXCLUDED."data"`;
  return n > 0;
}
