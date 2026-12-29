import { prisma } from "../prisma.js";
import { markSaved, restoreRooms, roomsDirty, snapshotRooms } from "./showdown.js";

/**
 * S5: Showdown games used to live only in memory, so a deploy mid-game ended everyone's round. Live rooms are now
 * saved (one ServerState row, every 2 seconds when something changed) and put back at startup with their clocks.
 */
const KEY = "showdown";

export async function startShowdownStore(): Promise<void> {
  try {
    const row = await prisma.serverState.findUnique({ where: { key: KEY } });
    const n = row ? restoreRooms(row.data as never) : 0;
    if (n) console.log(`Showdown: restored ${n} live game${n === 1 ? "" : "s"}.`);
  } catch (e) {
    console.warn("Couldn't restore Showdown games:", (e as Error).message);
  }
  let saving = false;
  setInterval(async () => {
    if (!roomsDirty || saving) return;
    saving = true;
    markSaved();
    try {
      const data = JSON.parse(JSON.stringify(snapshotRooms()));
      await prisma.serverState.upsert({ where: { key: KEY }, create: { key: KEY, data }, update: { data } });
    } catch (e) {
      console.warn("Couldn't save Showdown games:", (e as Error).message);
    } finally {
      saving = false;
    }
  }, 2_000).unref();
}
