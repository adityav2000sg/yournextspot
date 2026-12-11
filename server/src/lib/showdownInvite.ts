/**
 * Who a Showdown invite may reach: only accepted friends of the person inviting, never someone blocked either
 * way, never someone already in the game, never the inviter, each once, and only as many as there are seats.
 * Self-contained (no database) so it can be tested on its own.
 */
export function pickInvitees(
  requested: unknown,
  opts: { inviterId: string; friends: Set<string>; blocked: Set<string>; inRoom: Set<string>; seats: number },
): string[] {
  if (!Array.isArray(requested)) return [];
  const out: string[] = [];
  for (const id of requested) {
    if (out.length >= Math.max(0, opts.seats)) break;
    if (typeof id !== "string" || id.length === 0 || id.length > 64) continue;
    if (id === opts.inviterId || out.includes(id)) continue;
    if (!opts.friends.has(id) || opts.blocked.has(id) || opts.inRoom.has(id)) continue;
    out.push(id);
  }
  return out;
}
