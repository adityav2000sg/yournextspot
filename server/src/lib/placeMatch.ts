/** Lining up the same venue across people, however each of them saved it. */

export type MatchPlace = {
  key: string;
  name: string;
  experience: string;
  cuisine?: string | null;
  area?: string | null;
  city?: string | null;
  country?: string | null;
  lat?: number | null;
  lng?: number | null;
  applePlaceId?: string | null;
};

export function normName(s: string) {
  // Letters NFKD can't take apart (Wrocław, Smørrebrød, Straße) fold by hand.
  const latin = s.toLowerCase().replace(/ł/g, "l").replace(/ø/g, "o").replace(/æ/g, "ae").replace(/œ/g, "oe").replace(/ß/g, "ss").replace(/đ/g, "d").replace(/ı/g, "i").normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/&/g, " and ").replace(/[^a-z0-9]+/g, " ").trim();
  // A name with no Latin letters at all (شاي مخمخة, Τερας, 鳥しき) keeps its own, or every such name would be the same "".
  return latin || s.toLowerCase().normalize("NFKC").replace(/[^\p{L}\p{M}\p{N}]+/gu, " ").trim();
}

export function metres(a: Pick<MatchPlace, "lat" | "lng">, b: Pick<MatchPlace, "lat" | "lng">) {
  if (a.lat == null || a.lng == null || b.lat == null || b.lng == null) return Infinity;
  const r = Math.PI / 180;
  const dLat = (b.lat - a.lat) * r;
  const dLng = (b.lng - a.lng) * r;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(dLng / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
}

/** Groups places that are the same venue: same Apple ID, or same name within 200 m. */
export class PlaceIndex<T> {
  private byKey = new Map<string, number>();
  private byName = new Map<string, number[]>();
  readonly groups: { place: MatchPlace; items: T[] }[] = [];

  find(p: MatchPlace): number | undefined {
    const k = this.byKey.get(p.key);
    if (k !== undefined) return k;
    for (const i of this.byName.get(normName(p.name)) ?? []) {
      if (metres(this.groups[i].place, p) < 200) return i;
    }
    return undefined;
  }

  add(p: MatchPlace, item: T) {
    let i = this.find(p);
    if (i === undefined) {
      i = this.groups.length;
      this.groups.push({ place: p, items: [] });
      const n = normName(p.name);
      this.byName.set(n, [...(this.byName.get(n) ?? []), i]);
    }
    this.byKey.set(p.key, i);
    this.groups[i].items.push(item);
    return i;
  }
}

/**
 * The brand behind an outlet's name, so "Dumpling Darlings (Amoy Street)", "Dumpling Darlings @ Outram" and
 * "The Dumpling Darlings - Tanjong Pagar" all come out as "dumpling darlings". Pair it with the city.
 */
export function brandKey(name: string): string {
  let s = name.replace(/\s*[([].*?[)\]]\s*/g, " ");
  s = s.split(/\s*@\s*|\s+[|–—-]\s+/)[0];
  return normName(s).replace(/^the /, "");
}
