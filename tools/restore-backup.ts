/**
 * Restores a nightly backup (server/src/lib/backup.ts) into an EMPTY database that already has Chili's schema
 * (run `npx prisma migrate deploy` against it first).
 *
 *   DATABASE_URL=<new db> R2_ACCOUNT_ID=.. R2_ACCESS_KEY_ID=.. R2_SECRET_ACCESS_KEY=.. R2_BUCKET=chili-photos \
 *     npx tsx tools/restore-backup.ts 2026-12-14
 *
 * Foreign-key checks are switched off while loading (needs a superuser, which Railway's postgres user is), so tables
 * can load in any order. Sequences (memberNo, RateHit ids) are moved past the highest value afterwards.
 */
import zlib from "node:zlib";
import { prisma } from "../server/src/prisma.ts";
import { getObject } from "../server/src/lib/r2.ts";

const day = process.argv[2];
if (!/^\d{4}-\d{2}-\d{2}$/.test(day ?? "")) {
  console.error("Usage: tools/restore-backup.ts <YYYY-MM-DD>");
  process.exit(1);
}
const manifest = JSON.parse((await getObject(`backups/${day}/_manifest.json`)).toString("utf8")) as { tables: string[]; rows: number };
console.log(`Restoring ${day}: ${manifest.tables.length} tables, ${manifest.rows} rows`);
await prisma.$transaction(async (tx) => {
  await tx.$executeRawUnsafe("SET session_replication_role = replica");
  for (const table of manifest.tables) {
    const lines = zlib.gunzipSync(await getObject(`backups/${day}/${table}.ndjson.gz`)).toString("utf8").split("\n").filter(Boolean);
    for (let i = 0; i < lines.length; i += 1000) {
      const chunk = `[${lines.slice(i, i + 1000).join(",")}]`;
      await tx.$executeRawUnsafe(`INSERT INTO "${table}" SELECT * FROM json_populate_recordset(NULL::"${table}", $1::json)`, chunk);
    }
    console.log(`  ${table}: ${lines.length}`);
  }
  await tx.$executeRawUnsafe(`SELECT setval('"User_memberNo_seq"', COALESCE((SELECT MAX("memberNo") FROM "User"), 0) + 1, false)`);
  await tx.$executeRawUnsafe("SET session_replication_role = DEFAULT");
}, { timeout: 30 * 60_000 });
console.log("Done.");
await prisma.$disconnect();
