import zlib from "node:zlib";
import { Prisma } from "@prisma/client";
import { prisma } from "../prisma.js";
import { hasR2 } from "../env.js";
import { getObject } from "./r2.js";
import { backupDays } from "./backup.js";
import { sendAdminEmail } from "./email.js";

/**
 * N23 Monthly restore drill: proves last night's backup really loads. Every table of the newest backup is restored
 * into a throwaway schema ("restore_drill") in the same database, shaped like the live table, then counted against
 * the backup and dropped. Nothing live is touched. Runs on the 2nd of each month at about 04:00 Singapore time
 * (after the 03:00 backup); editors can run it now from the dashboard. The result is kept in ServerState
 * "restoreDrill"; a failure is emailed to the editors.
 */
export type DrillResult = { at: string; day: string | null; ok: boolean; tables: number; rows: number; seconds: number; error?: string; mismatched?: string[] };
const SCHEMA = "restore_drill";
const q = (s: string) => `"${s.replace(/"/g, "")}"`;

export async function runDrill(): Promise<DrillResult> {
  const started = Date.now();
  const at = new Date().toISOString();
  let day: string | null = null;
  try {
    if (!hasR2) throw new Error("R2 isn't configured, so there are no backups to restore.");
    day = (await backupDays())[0]?.day ?? null;
    if (!day) throw new Error("No backups found.");
    const manifest = JSON.parse((await getObject(`backups/${day}/_manifest.json`)).toString("utf8")) as { tables: string[]; rows: number };
    let rows = 0;
    const mismatched: string[] = [];
    await prisma.$executeRawUnsafe(`DROP SCHEMA IF EXISTS ${q(SCHEMA)} CASCADE`);
    await prisma.$executeRawUnsafe(`CREATE SCHEMA ${q(SCHEMA)}`);
    try {
      for (const table of manifest.tables) {
        const lines = zlib.gunzipSync(await getObject(`backups/${day}/${table}.ndjson.gz`)).toString("utf8").split("\n").filter(Boolean);
        await prisma.$executeRawUnsafe(`CREATE TABLE ${q(SCHEMA)}.${q(table)} (LIKE public.${q(table)} INCLUDING DEFAULTS)`);
        for (let i = 0; i < lines.length; i += 1000) {
          await prisma.$executeRawUnsafe(
            `INSERT INTO ${q(SCHEMA)}.${q(table)} SELECT * FROM json_populate_recordset(NULL::${q(SCHEMA)}.${q(table)}, $1::json)`,
            `[${lines.slice(i, i + 1000).join(",")}]`,
          );
        }
        const [{ n }] = await prisma.$queryRawUnsafe<{ n: number }[]>(`SELECT COUNT(*)::int AS n FROM ${q(SCHEMA)}.${q(table)}`);
        if (n !== lines.length) mismatched.push(`${table} ${n}/${lines.length}`);
        rows += n;
      }
    } finally {
      await prisma.$executeRawUnsafe(`DROP SCHEMA IF EXISTS ${q(SCHEMA)} CASCADE`).catch(() => 0);
    }
    const ok = mismatched.length === 0 && rows === manifest.rows;
    return { at, day, ok, tables: manifest.tables.length, rows, seconds: Math.round((Date.now() - started) / 1000), ...(ok ? {} : { error: `Restored ${rows} of ${manifest.rows} rows.`, mismatched }) };
  } catch (e) {
    return { at, day, ok: false, tables: 0, rows: 0, seconds: Math.round((Date.now() - started) / 1000), error: (e as Error).message };
  }
}

export async function drillAndRecord(): Promise<DrillResult> {
  const r = await runDrill();
  await prisma.serverState.upsert({
    where: { key: "restoreDrill" },
    create: { key: "restoreDrill", data: r as unknown as Prisma.InputJsonValue },
    update: { data: r as unknown as Prisma.InputJsonValue },
  });
  if (r.ok) console.log(`Restore drill OK: backup ${r.day}, ${r.tables} tables, ${r.rows} rows in ${r.seconds}s.`);
  else {
    console.error("Restore drill FAILED:", r.error);
    await sendAdminEmail("Chili restore drill FAILED", `The monthly restore drill couldn't load backup ${r.day ?? "(none)"}.\n\n${r.error ?? ""}\n${(r.mismatched ?? []).join("\n")}`).catch(() => null);
  }
  return r;
}

export async function lastDrill(): Promise<DrillResult | null> {
  const s = await prisma.serverState.findUnique({ where: { key: "restoreDrill" } }).catch(() => null);
  return (s?.data as DrillResult | undefined) ?? null;
}

export function startRestoreDrill() {
  if (!hasR2) return;
  let lastMonth = "";
  setInterval(() => {
    const sg = new Date(Date.now() + 8 * 3_600_000);
    const month = sg.toISOString().slice(0, 7);
    if (sg.getUTCDate() !== 2 || sg.getUTCHours() !== 4 || lastMonth === month) return;
    lastMonth = month;
    void drillAndRecord();
  }, 5 * 60_000).unref();
}
