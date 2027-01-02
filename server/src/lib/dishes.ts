/**
 * What someone ordered on a visit. Apps from 1.3.2 store dishes one per row with a count: answers.dishes, a JSON list
 * of {name, qty} (or the list itself). Older visits only have answers.order as typed ("Iced latte, chorizo, eggs and
 * avo"), which can't be split safely, since a comma can sit inside one dish, so that comes back as written.
 */
/** star: a favourite of whoever had it. Only sent when it is one. */
export type Dish = { name: string; qty: number; star?: true };

export function parseDishes(raw: unknown): Dish[] {
  let list: unknown = raw;
  if (typeof raw === "string") {
    try { list = JSON.parse(raw); } catch { return []; }
  }
  if (!Array.isArray(list)) return [];
  const out: Dish[] = [];
  for (const d of list) {
    const name = typeof d === "string" ? d : typeof d?.name === "string" ? d.name : "";
    const qty = typeof d?.qty === "number" && Number.isFinite(d.qty) ? Math.min(99, Math.max(1, Math.round(d.qty))) : 1;
    const clean = name.replace(/\s+/g, " ").trim().slice(0, 80);
    if (clean) out.push({ name: clean, qty, ...(d?.star === true ? { star: true as const } : {}) });
    if (out.length >= 30) break;
  }
  return out;
}

const LEGACY_ORDER_KEYS = ["order", "The dish", "Your order", "Your poison"];

export function visitDishes(answers: Record<string, unknown>): { dishes: Dish[]; ordered?: string } {
  const dishes = parseDishes(answers.dishes);
  if (dishes.length) return { dishes };
  for (const k of LEGACY_ORDER_KEYS) {
    const v = answers[k];
    if (typeof v === "string" && v.trim()) return { dishes: [], ordered: v.trim().slice(0, 300) };
  }
  return { dishes: [] };
}

/** The dish they starred, if there is one and it's short enough for a lock screen. */
export function parseStarred(raw: unknown): string | null {
  let list: unknown = raw;
  if (typeof raw === "string") { try { list = JSON.parse(raw); } catch { return null; } }
  if (!Array.isArray(list)) return null;
  const d = list.find((x) => x && typeof x === "object" && (x as { star?: unknown }).star === true) as { name?: unknown } | undefined;
  const name = typeof d?.name === "string" ? d.name.trim() : "";
  return name && name.length <= 40 ? name : null;
}
