import zlib from "node:zlib";
import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { hasR2 } from "../env.js";
import { listKeys, putObject, removeObjects } from "./r2.js";

/**
 * S1: a nightly copy of the whole database in our own Cloudflare R2 bucket (private, the same one as visit photos),
 * so Chili survives losing its Railway database. One gzipped NDJSON file per table under backups/<YYYY-MM-DD>/,
 * kept 30 days. tools/restore-backup.ts loads a day back into an empty database. Runs at about 03:00 Singapore time.
 * Rate-limit hits are skipped (they expire within a day anyway).
 */
const KEEP_DAYS = 30;
const SKIP = new Set(["RateHit"]);
const BATCH = 5_000;

export function tables(): string[] {
  return Prisma.dmmf.datamodel.models.map((m) => m.dbName ?? m.name).filter((t) => !SKIP.has(t));
}

export async function backupNow(day = new Date().toISOString().slice(0, 10)): Promise<{ day: string; tables: number; rows: number; bytes: number }> {
  if (!hasR2) throw new Error("R2 isn't configured, so there's nowhere to put the backup.");
  let rows = 0, bytes = 0;
  const list = tables();
  for (const table of list) {
    const lines: string[] = [];
    for (let offset = 0; ; offset += BATCH) {
      const batch = await prisma.$queryRawUnsafe<{ j: unknown }[]>(`SELECT row_to_json(t) AS j FROM "${table.replace(/"/g, "")}" t ORDER BY ctid LIMIT ${BATCH} OFFSET ${offset}`);
      for (const b of batch) lines.push(JSON.stringify(b.j));
      if (batch.length < BATCH) break;
    }
    const gz = zlib.gzipSync(Buffer.from(lines.join("\n"), "utf8"));
    await putObject(`backups/${day}/${table}.ndjson.gz`, gz, "application/gzip");
    rows += lines.length;
    bytes += gz.length;
  }
  await putObject(`backups/${day}/_manifest.json`, Buffer.from(JSON.stringify({ day, tables: list, rows, bytes, at: new Date().toISOString() })), "application/json");
  // Older than KEEP_DAYS: gone.
  const cutoff = new Date(Date.now() - KEEP_DAYS * 86_400_000).toISOString().slice(0, 10);
  const old = (await listKeys("backups/")).filter((k) => (k.key.split("/")[1] ?? "9999") < cutoff).map((k) => k.key);
  await removeObjects(old);
  return { day, tables: list.length, rows, bytes };
}

/** The days we have, newest first, with their size. */
export async function backupDays(): Promise<{ day: string; bytes: number }[]> {
  if (!hasR2) return [];
  const by = new Map<string, number>();
  for (const k of await listKeys("backups/")) {
    const day = k.key.split("/")[1];
    if (day) by.set(day, (by.get(day) ?? 0) + k.size);
  }
  return [...by.entries()].map(([day, b]) => ({ day, bytes: b })).sort((a, b) => b.day.localeCompare(a.day));
}

export function startBackups() {
  if (!hasR2) {
    console.warn("Nightly backups are off: R2 isn't configured.");
    return;
  }
  let lastDay = "";
  setInterval(async () => {
    // 03:00-03:59 Singapore time, once a day.
    const sg = new Date(Date.now() + 8 * 3_600_000);
    const day = sg.toISOString().slice(0, 10);
    if (sg.getUTCHours() !== 3 || lastDay === day) return;
    lastDay = day;
    try {
      const r = await backupNow(day);
      console.log(`Backup ${r.day}: ${r.tables} tables, ${r.rows} rows, ${(r.bytes / 1e6).toFixed(1)} MB.`);
    } catch (e) {
      console.error("Nightly backup FAILED:", e);
    }
  }, 5 * 60_000).unref();
}
